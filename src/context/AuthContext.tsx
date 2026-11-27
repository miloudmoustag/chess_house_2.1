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
  sendMagicLink: (email: string) => Promise<{ error?: string }>;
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

      const { data: profile } = await supabase
        .from('profiles')
        .select('display_name, show_on_leaderboard, faculty')
        .eq('id', id)
        .maybeSingle();

      if (!profile) {
        const insertPayload: Record<string, unknown> = {
          id,
          display_name: metaName,
          role: 'member',
          show_on_leaderboard: false,
        };
        if (typeof userMeta?.phone === 'string' && userMeta.phone.trim()) {
          insertPayload.phone = userMeta.phone.trim();
        }
        if (metaFaculty) {
          insertPayload.faculty = metaFaculty;
        }
        if (typeof userMeta?.chess_elo === 'number') {
          insertPayload.chess_elo = userMeta.chess_elo;
        }
        if (typeof userMeta?.preferred_piece === 'string' && userMeta.preferred_piece.trim()) {
          insertPayload.preferred_piece = userMeta.preferred_piece.trim();
        }
        await supabase.from('profiles').insert(insertPayload);
      } else if (pendingFaculty) {
        await supabase.from('profiles').update({ faculty: pendingFaculty }).eq('id', id);
      }
      if (pendingFaculty) {
        localStorage.removeItem(PENDING_FACULTY_KEY);
      }

      setUser({
        id,
        email,
        displayName: profile?.display_name || metaName,
        role: 'member',
        showOnLeaderboard: Boolean(profile?.show_on_leaderboard),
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
      await supabase.from('profiles').update({ faculty: cleanFaculty }).eq('id', data.user.id);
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
    const cleanName = displayName.trim() || `${meta?.firstName ?? ''} ${meta?.lastName ?? ''}`.trim() || email.split('@')[0];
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
    if (data.user) {
      await supabase.from('profiles').upsert({
        id: data.user.id,
        display_name: cleanName,
        phone: meta?.phone?.trim() || '',
        faculty: meta?.faculty?.trim() || '',
        chess_elo: meta?.chessElo ?? null,
        preferred_piece: meta?.preferredPiece || 'p',
        role: 'member',
        show_on_leaderboard: false,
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

    // Verify Google OAuth provider is enabled in Supabase before redirecting away from the page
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

    // Google blocks rendering inside iframes (X-Frame-Options). Navigate top-level if possible,
    // or return the OAuth URL so the page can offer a direct new-tab link.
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
      // Cross-origin iframe blocks window.top navigation — fall through to link UI
    }
    return { oauthUrl: data.url };
  };

  const sendMagicLink = async (email: string) => {
    if (!supabase) {
      previewSignInAs(email, email.split('@')[0] || 'Member');
      return {};
    }
    const { error } = await supabase.auth.signInWithOtp({
      email,
      options: { emailRedirectTo: window.location.origin + '/my-chess-house' },
    });
    return error ? { error: error.message } : {};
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
      await supabase.from('profiles').update({ show_on_leaderboard: optIn }).eq('id', user.id);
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
