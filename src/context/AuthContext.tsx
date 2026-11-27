import React, { createContext, useContext, useEffect, useState } from 'react';
import { isSupabaseConfigured, supabase, supabasePublishableKey, supabaseUrl } from '../lib/supabase';

export type UserRole = 'member';

export interface AuthUser {
  id: string;
  email: string;
  displayName: string;
  role: UserRole;
  showOnLeaderboard: boolean;
  accessToken: string;
}

export interface SignUpMeta {
  firstName?: string;
  lastName?: string;
  phone?: string;
  faculty?: string;
  chessElo?: number | null;
  preferredPiece?: string;
}

interface AuthContextValue {
  user: AuthUser | null;
  loading: boolean;
  isSupabaseReady: boolean;
  signInWithPassword: (email: string, password: string, meta?: { faculty?: string }) => Promise<{ error?: string }>;
  signUpWithPassword: (
    email: string,
    password: string,
    displayName: string,
    meta?: SignUpMeta
  ) => Promise<{ error?: string }>;
  signInWithGoogle: (meta?: { faculty?: string }) => Promise<{ error?: string; oauthUrl?: string }>;
  sendMagicLink: (email: string, meta?: { faculty?: string }) => Promise<{ error?: string }>;
  verifyEmailCode: (email: string, code: string, meta?: { faculty?: string }) => Promise<{ error?: string }>;
  signOut: () => Promise<void>;
  updateLeaderboardOptIn: (optIn: boolean) => Promise<void>;
}

const AuthContext = createContext<AuthContextValue | null>(null);
const PREVIEW_USER_KEY = 'ch_preview_user';
const PENDING_FACULTY_KEY = 'ch_pending_faculty';

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [user, setUser] = useState<AuthUser | null>(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let active = true;

    async function loadSession() {
      if (!supabase) {
        try {
          const raw = localStorage.getItem(PREVIEW_USER_KEY);
          if (raw && active) {
            const parsed = JSON.parse(raw) as AuthUser;
            setUser({ ...parsed, role: 'member' });
          }
        } catch {
          // ignore
        }
        if (active) setLoading(false);
        return;
      }

      const { data } = await supabase.auth.getSession();
      if (data.session && active) {
        await hydrateSupabaseUser(
          data.session.user.id,
          data.session.user.email ?? '',
          data.session.access_token,
          data.session.user.user_metadata
        );
      }
      if (active) setLoading(false);

      const { data: listener } = supabase.auth.onAuthStateChange(async (_event, session) => {
        if (!active) return;
        if (session?.user) {
          await hydrateSupabaseUser(
            session.user.id,
            session.user.email ?? '',
            session.access_token,
            session.user.user_metadata
          );
        } else {
          setUser(null);
        }
      });

      return () => {
        listener.subscription.unsubscribe();
      };
    }

    async function hydrateSupabaseUser(
      id: string,
      email: string,
      accessToken: string,
      userMeta?: Record<string, unknown>
    ) {
      if (!supabase) return;
      const metaName =
        (typeof userMeta?.display_name === 'string' && userMeta.display_name.trim()) ||
        (typeof userMeta?.full_name === 'string' && userMeta.full_name.trim()) ||
        (typeof userMeta?.name === 'string' && userMeta.name.trim()) ||
        email.split('@')[0] ||
        'Member';

      const pendingFaculty = localStorage.getItem(PENDING_FACULTY_KEY) || '';
      const metaFaculty =
        (typeof userMeta?.faculty === 'string' && userMeta.faculty.trim()) || pendingFaculty;

      // Read account preferences (`member_accounts`) and member roster row (`profiles`)
      const [{ data: account }, { data: profileRow }] = await Promise.all([
        supabase
          .from('member_accounts')
          .select('display_name, show_on_leaderboard')
          .eq('id', id)
          .maybeSingle(),
        supabase
          .from('profiles')
          .select('first_name, last_name, faculty')
          .eq('user_id', id)
          .maybeSingle(),
      ]);

      // Ensure account & profile sync (also applies pending faculty selected before Google/OTP redirect)
      if (!account || !profileRow || metaFaculty) {
        await supabase.rpc('sync_my_member_profile', {
          p_first_name: typeof userMeta?.first_name === 'string' ? userMeta.first_name.trim() || null : null,
          p_last_name: typeof userMeta?.last_name === 'string' ? userMeta.last_name.trim() || null : null,
          p_display_name: account?.display_name || metaName,
          p_phone: typeof userMeta?.phone === 'string' ? userMeta.phone.trim() || null : null,
          p_faculty: metaFaculty || null,
          p_chess_elo: typeof userMeta?.chess_elo === 'number' ? userMeta.chess_elo : null,
          p_preferred_piece: typeof userMeta?.preferred_piece === 'string' ? userMeta.preferred_piece.trim() || null : null,
        });
      }

      if (pendingFaculty) {
        localStorage.removeItem(PENDING_FACULTY_KEY);
      }

      const rosterFullName = [profileRow?.first_name, profileRow?.last_name].filter(Boolean).join(' ').trim();
      setUser({
        id,
        email,
        displayName: account?.display_name || rosterFullName || metaName,
        role: 'member',
        showOnLeaderboard: Boolean(account?.show_on_leaderboard),
        accessToken,
      });
    }

    loadSession();
    return () => {
      active = false;
    };
  }, []);

  const signInWithPassword = async (email: string, password: string, meta?: { faculty?: string }) => {
    const cleanFaculty = meta?.faculty?.trim() || '';
    if (!supabase) {
      previewSignInAs(email, email.split('@')[0] || 'Member', cleanFaculty || undefined);
      return {};
    }
    if (cleanFaculty) {
      localStorage.setItem(PENDING_FACULTY_KEY, cleanFaculty);
    }
    const { data, error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) {
      localStorage.removeItem(PENDING_FACULTY_KEY);
      return { error: error.message };
    }
    if (cleanFaculty && data.user) {
      await supabase.rpc('sync_my_member_profile', { p_faculty: cleanFaculty });
      localStorage.removeItem(PENDING_FACULTY_KEY);
    }
    return {};
  };

  const signUpWithPassword = async (
    email: string,
    password: string,
    displayName: string,
    meta?: SignUpMeta
  ) => {
    const cleanName =
      displayName.trim() || `${meta?.firstName ?? ''} ${meta?.lastName ?? ''}`.trim() || email.split('@')[0];
    if (!supabase) {
      previewSignInAs(email, cleanName, meta?.faculty?.trim() || undefined);
      if (meta && (meta.phone || meta.faculty || meta.chessElo || meta.preferredPiece)) {
        await fetch('/api/passport', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer preview:member:${email}`,
          },
          body: JSON.stringify({
            action: 'update_profile',
            displayName: cleanName,
            firstName: meta.firstName?.trim() || '',
            lastName: meta.lastName?.trim() || '',
            phone: meta.phone || '',
            faculty: meta.faculty?.trim() || '',
            chessElo: meta.chessElo ?? null,
            preferredPiece: meta.preferredPiece || 'p',
          }),
        }).catch(() => null);
      }
      return {};
    }
    const { data, error } = await supabase.auth.signUp({
      email,
      password,
      options: {
        emailRedirectTo: window.location.origin + '/my-chess-house',
        data: {
          display_name: cleanName,
          first_name: meta?.firstName?.trim() || undefined,
          last_name: meta?.lastName?.trim() || undefined,
          phone: meta?.phone?.trim() || undefined,
          faculty: meta?.faculty?.trim() || undefined,
          chess_elo: meta?.chessElo ?? undefined,
          preferred_piece: meta?.preferredPiece || 'p',
        },
      },
    });
    if (error) return { error: error.message };
    if (data.session && data.user) {
      await supabase.rpc('sync_my_member_profile', {
        p_first_name: meta?.firstName?.trim() || null,
        p_last_name: meta?.lastName?.trim() || null,
        p_display_name: cleanName,
        p_phone: meta?.phone?.trim() || '',
        p_faculty: meta?.faculty?.trim() || null,
        p_chess_elo: meta?.chessElo ?? null,
        p_preferred_piece: meta?.preferredPiece || 'p',
      });
    }
    return {};
  };

  const signInWithGoogle = async (meta?: { faculty?: string }): Promise<{ error?: string; oauthUrl?: string }> => {
    const cleanFaculty = meta?.faculty?.trim() || '';
    if (!supabase || !supabaseUrl || !supabasePublishableKey) {
      return {
        error:
          'Google sign-in requires Supabase authentication to be configured. Please sign up or sign in with your own email below.',
      };
    }

    try {
      const settingsRes = await fetch(`${supabaseUrl}/auth/v1/settings`, {
        headers: { apikey: supabasePublishableKey },
      });
      if (settingsRes.ok) {
        const settingsData = (await settingsRes.json()) as { external?: { google?: boolean } };
        if (settingsData?.external && settingsData.external.google === false) {
          return {
            error:
              'Google OAuth is not enabled yet in Supabase (Authentication → Providers → Google). Enable Google in your Supabase Dashboard or sign in with your email below.',
          };
        }
      }
    } catch {
      // Proceed to signInWithOAuth if settings preflight is unreachable
    }

    if (cleanFaculty) {
      localStorage.setItem(PENDING_FACULTY_KEY, cleanFaculty);
    }

    const { data, error } = await supabase.auth.signInWithOAuth({
      provider: 'google',
      options: {
        redirectTo: window.location.origin + '/my-chess-house',
        skipBrowserRedirect: true,
        queryParams: {
          prompt: 'select_account',
          access_type: 'offline',
        },
      },
    });
    if (error) return { error: error.message };
    if (!data?.url) return { error: 'Unable to start Google sign-in.' };

    const inIframe = window.self !== window.top;
    if (!inIframe) {
      window.location.assign(data.url);
      return {};
    }
    try {
      if (window.top) {
        window.top.location.href = data.url;
        return {};
      }
    } catch {
      // Cross-origin iframe blocks window.top navigation
    }
    return { oauthUrl: data.url };
  };

  const sendMagicLink = async (email: string, meta?: { faculty?: string }) => {
    const cleanFaculty = meta?.faculty?.trim() || '';
    if (!supabase) {
      previewSignInAs(email, email.split('@')[0] || 'Member', cleanFaculty || undefined);
      return {};
    }
    if (cleanFaculty) {
      localStorage.setItem(PENDING_FACULTY_KEY, cleanFaculty);
    }
    const { error } = await supabase.auth.signInWithOtp({
      email: email.trim(),
      options: {
        shouldCreateUser: true,
        emailRedirectTo: window.location.origin + '/my-chess-house',
      },
    });
    if (error) {
      localStorage.removeItem(PENDING_FACULTY_KEY);
      return { error: error.message };
    }
    return {};
  };

  const verifyEmailCode = async (email: string, code: string, meta?: { faculty?: string }) => {
    const cleanFaculty = meta?.faculty?.trim() || '';
    if (!supabase) {
      previewSignInAs(email, email.split('@')[0] || 'Member', cleanFaculty || undefined);
      return {};
    }
    if (cleanFaculty) {
      localStorage.setItem(PENDING_FACULTY_KEY, cleanFaculty);
    }
    const { data, error } = await supabase.auth.verifyOtp({
      email: email.trim(),
      token: code.trim(),
      type: 'email',
    });
    if (error) {
      localStorage.removeItem(PENDING_FACULTY_KEY);
      return { error: error.message };
    }
    if (cleanFaculty && data.user) {
      await supabase.rpc('sync_my_member_profile', { p_faculty: cleanFaculty });
      localStorage.removeItem(PENDING_FACULTY_KEY);
    }
    return {};
  };

  const signOut = async () => {
    if (supabase) {
      await supabase.auth.signOut();
    } else {
      localStorage.removeItem(PREVIEW_USER_KEY);
    }
    setUser(null);
  };

  const updateLeaderboardOptIn = async (optIn: boolean) => {
    if (!user) return;
    if (supabase) {
      await supabase.rpc('sync_my_member_profile', { p_show_on_leaderboard: optIn });
    } else {
      const updated = { ...user, showOnLeaderboard: optIn };
      localStorage.setItem(PREVIEW_USER_KEY, JSON.stringify(updated));
      await fetch('/api/passport', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${user.accessToken}`,
        },
        body: JSON.stringify({
          action: 'update_profile',
          showOnLeaderboard: optIn,
        }),
      }).catch(() => null);
    }
    setUser({ ...user, showOnLeaderboard: optIn });
  };

  const previewSignInAs = (email: string, displayName: string, faculty?: string) => {
    const previewUser: AuthUser = {
      id: `preview-${email}`,
      email,
      displayName,
      role: 'member',
      showOnLeaderboard: false,
      accessToken: `preview:member:${email}`,
    };
    localStorage.setItem(PREVIEW_USER_KEY, JSON.stringify(previewUser));
    setUser(previewUser);
    if (faculty?.trim()) {
      fetch('/api/passport', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer preview:member:${email}`,
        },
        body: JSON.stringify({
          action: 'update_profile',
          faculty: faculty.trim(),
        }),
      }).catch(() => null);
    }
  };

  return (
    <AuthContext.Provider
      value={{
        user,
        loading,
        isSupabaseReady: isSupabaseConfigured,
        signInWithPassword,
        signUpWithPassword,
        signInWithGoogle,
        sendMagicLink,
        verifyEmailCode,
        signOut,
        updateLeaderboardOptIn,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
};

export function useAuth(): AuthContextValue {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth must be used inside AuthProvider');
  return ctx;
}
