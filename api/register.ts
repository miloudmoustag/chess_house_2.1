import type { VercelRequest, VercelResponse } from '@vercel/node';
import { getSupabaseUserClient, verifyBearerUser } from './_lib/supabaseAdmin';
import { verifyTurnstileToken } from './_lib/turnstile';
import { checkIpRateLimit, getClientIp } from './_lib/rateLimit';
import { cleanString, isHoneypotTriggered, safeJsonBody } from './_lib/validation';
import { localRegisterAuthenticatedPlayer } from './_lib/localStore';

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'POST') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const ip = getClientIp(req.headers);
  if (!checkIpRateLimit(`register:${ip}`, 15, 60_000)) {
    return res.status(429).json({ error: 'Too many requests. Please wait a minute.' });
  }

  const body = safeJsonBody(req.body);
  if (isHoneypotTriggered(body)) {
    return res.status(400).json({ status: 'invalid' });
  }

  const turnstileOk = await verifyTurnstileToken(cleanString(body.turnstileToken, 2048), ip);
  if (!turnstileOk) {
    return res.status(403).json({ error: 'Verification failed' });
  }

  const authUser = await verifyBearerUser(req.headers.authorization as string | undefined);
  if (!authUser) {
    return res.status(401).json({ status: 'auth_required', error: 'Sign in required' });
  }

  const tournamentId = cleanString(body.tournamentId, 100);
  const category = cleanString(body.category, 16) === 'women' ? 'women' : 'open';
  const submittedFaculty = cleanString(body.faculty, 140);

  if (!tournamentId) {
    return res.status(400).json({ status: 'invalid' });
  }

  try {
    const userClient = getSupabaseUserClient(req.headers.authorization as string | undefined);
    if (!userClient) {
      const result = localRegisterAuthenticatedPlayer({
        userId: authUser.id,
        email: authUser.email || '',
        tournamentId,
        category,
        facultyInput: submittedFaculty,
      });
      return res.status(200).json(result);
    }

    const { data, error } = await userClient.rpc('register_my_tournament_seat', {
      p_tournament_id: tournamentId,
      p_category: category,
      p_faculty: submittedFaculty || null,
    });

    if (error || !data) {
      return res.status(500).json({ error: 'Registration could not be completed' });
    }

    return res.status(200).json(data);
  } catch {
    return res.status(500).json({ error: 'Registration could not be completed' });
  }
}
