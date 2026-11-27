import type { VercelRequest, VercelResponse } from '@vercel/node';
import { getSupabasePublic } from './_lib/supabaseAdmin';
import { getLocalPublicRegistrationName, localGetTournamentStandings, localStore } from './_lib/localStore';
import { computeStandings, GameResult, SwissGameRecord, SwissPlayer } from '../src/lib/swiss';

export default async function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }

  const slugOrId = typeof req.query.tournament === 'string' ? req.query.tournament : 'internal-rapid-nov-2026';
  const category = req.query.category === 'women' ? 'women' : req.query.category === 'open' ? 'open' : undefined;

  try {
    const client = getSupabasePublic();
    if (!client) {
      const t = localStore.tournaments.find((x) => x.id === slugOrId || x.slug === slugOrId) ?? localStore.tournaments[0];
      const rounds = localStore.rounds.filter(
        (rd) => rd.tournament_id === t.id && rd.is_published && (!category || rd.category === category)
      );
      const confirmedRegs = localStore.registrations.filter(
        (r) => r.tournament_id === t.id && r.status === 'confirmed'
      );
      const regMap = new Map(
        confirmedRegs.map((r, idx) => [r.id, getLocalPublicRegistrationName(r.id, idx + 1)])
      );
      const roundsWithGames = rounds.map((rd) => ({
        ...rd,
        games: localStore.games
          .filter((g) => g.round_id === rd.id)
          .sort((a, b) => a.board - b.board)
          .map((g) => ({
            ...g,
            whiteName: regMap.get(g.white_registration_id) ?? 'Club Player',
            blackName: g.black_registration_id ? regMap.get(g.black_registration_id) ?? 'Club Player' : 'BYE',
          })),
      }));

      const standingsOpen = localGetTournamentStandings(t.id, 'open', false);
      const standingsWomen = localGetTournamentStandings(t.id, 'women', false);

      return res.status(200).json({
        tournamentId: t.id,
        rounds: roundsWithGames,
        standings: {
          open: standingsOpen,
          women: standingsWomen,
        },
      });
    }

    const { data, error } = await client.rpc('get_public_tournament_standings', {
      p_tournament_slug: slugOrId,
    });

    if (error || !data || !data.tournament_id) {
      return res.status(404).json({ error: 'Tournament not found' });
    }

    const payload = data as {
      tournament_id: string;
      players: { id: string; full_name: string; category: 'open' | 'women' }[];
      rounds: { id: string; tournament_id: string; round_number: number; category: 'open' | 'women'; is_published: boolean }[];
      games: {
        id: string;
        round_id: string;
        tournament_id: string;
        board: number;
        white_registration_id: string;
        black_registration_id: string | null;
        result: GameResult;
      }[];
    };

    const regMap = new Map(payload.players.map((r) => [r.id, r]));
    const roundMap = new Map(payload.rounds.map((rd) => [rd.id, rd]));

    const publishedGames: SwissGameRecord[] = payload.games
      .filter((g) => roundMap.has(g.round_id))
      .map((g) => ({
        roundNumber: roundMap.get(g.round_id)!.round_number,
        board: g.board,
        whiteId: g.white_registration_id,
        blackId: g.black_registration_id,
        result: g.result,
      }));

    const players: SwissPlayer[] = payload.players.map((r, idx) => ({
      id: r.id,
      name: r.full_name,
      category: r.category,
      seedOrder: idx + 1,
    }));

    const roundsWithGames = payload.rounds
      .filter((rd) => !category || rd.category === category)
      .map((rd) => ({
        ...rd,
        games: payload.games
          .filter((g) => g.round_id === rd.id)
          .sort((a, b) => a.board - b.board)
          .map((g) => ({
            ...g,
            whiteName: regMap.get(g.white_registration_id)?.full_name ?? 'Club Player',
            blackName: g.black_registration_id ? regMap.get(g.black_registration_id)?.full_name ?? 'Club Player' : 'BYE',
          })),
      }));

    return res.status(200).json({
      tournamentId: payload.tournament_id,
      rounds: roundsWithGames,
      standings: {
        open: computeStandings(players, publishedGames, 'open'),
        women: computeStandings(players, publishedGames, 'women'),
      },
    });
  } catch {
    return res.status(500).json({ error: 'Unable to load standings' });
  }
}
