# Training review and social features (3.3.2)

The client intentionally fails closed for partner discovery and friend live viewing until
the reviewed `profile-privacy-3.3.2.sql` functions are deployed. No migration was applied.

Before release, exercise in an isolated staging database with authenticated owner, mutual
friend, unrelated viewer, blocked viewer and anonymous roles:

- Private profile, private training interest, non-discoverable profile, blocked relationship:
  partner endpoint returns no row. Public interests permit matching only selected focus.
- Similar 5K requires both public PR permissions and plausible shared records within 15%;
  private/missing records return no match, exact times are not in the response.
- Live viewer requires mutual follows, presence consent and section audience, live session
  consent and fresh training presence. Test revocation, stale presence, paused/completed
  sessions, sign-out and changing owner while requesting. No route or biometric data returned.
- Recheck profile goals on every viewer role; only owner may read/modify them.
- Exercise native chart/report, record PNG sharing, VoiceOver and iPhone/iPad layout.
