-- Run after applying migrations to a disposable database.
do $$ begin
 if private.arena_club_duel_points(12,10,false,false,false) is distinct from 1 then raise exception 'higher wins'; end if;
 if private.arena_club_duel_points(8,10,true,true,true) is distinct from 2 then raise exception 'captain time win'; end if;
 if private.arena_club_duel_points(null,10,true,true,true) is distinct from 0 then raise exception 'missed time'; end if;
 if private.arena_club_duel_points(10,10,false,true,true) is distinct from 1 then raise exception 'captain tie'; end if;
 if private.arena_club_duel_points(10,null,false,false,false) is distinct from 1 then raise exception 'unmatched valid result'; end if;
 if private.arena_club_duel_points(null,null,false,false,false) is distinct from 0 then raise exception 'both missed'; end if;
end $$;
