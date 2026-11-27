import { createClient, SupabaseClient } from '@supabase/supabase-js';

let cachedPublicClient: SupabaseClient | null = null;

function resolveSupabaseUrl(): string | undefined {
  return process.env.SUPABASE_URL || process.env.VITE_SUPABASE_URL;
}

function resolveSupabasePublishableKey(): string | undefined {
  return (
    process.env.SUPABASE_PUBLISHABLE_KEY ||
    process.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
    process.env.SUPABASE_ANON_KEY ||
    process.env.VITE_SUPABASE_ANON_KEY
  );
}

export function isSupabaseServerConfigured(): boolean {
  return Boolean(resolveSupabaseUrl() && resolveSupabasePublishableKey());
}

export function getSupabasePublic(): SupabaseClient | null {
  const url = resolveSupabaseUrl();
  const key = resolveSupabasePublishableKey();
  if (!url || !key) return null;
  if (!cachedPublicClient) {
    cachedPublicClient = createClient(url, key, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
  }
  return cachedPublicClient;
}

export function getSupabaseUserClient(authHeader: string | undefined): SupabaseClient | null {
  const url = resolveSupabaseUrl();
  const key = resolveSupabasePublishableKey();
  if (!url || !key) return null;
  if (!authHeader || !authHeader.startsWith('Bearer ')) return null;
  const token = authHeader.slice(7).trim();
  if (!token) return null;

  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: {
      headers: {
        Authorization: `Bearer ${token}`,
      },
    },
  });
}

export interface VerifiedAuthUser {
  id: string;
  email?: string;
  role: 'member';
}

export async function verifyBearerUser(authHeader: string | undefined): Promise<VerifiedAuthUser | null> {
  if (!authHeader || !authHeader.startsWith('Bearer ')) return null;
  const token = authHeader.slice(7).trim();
  if (!token) return null;

  const client = getSupabasePublic();
  if (!client) {
    // Preview fallback session token format: "preview:member:<email>"
    if (token.startsWith('preview:')) {
      const parts = token.split(':');
      const email = parts.slice(2).join(':') || 'member@usms.ac.ma';
      return { id: `preview-${email}`, email, role: 'member' };
    }
    return null;
  }

  const { data, error } = await client.auth.getUser(token);
  if (error || !data.user) return null;

  return {
    id: data.user.id,
    email: data.user.email,
    role: 'member',
  };
}
