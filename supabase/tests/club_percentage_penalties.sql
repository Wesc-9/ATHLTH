-- Run against a disposable migrated database.
do $$ begin
 if private.arena_club_adjust_measurement(100,5,false) is distinct from 95 then raise exception 'weight reduction'; end if;
 if private.arena_club_adjust_measurement(1200,5,true) is distinct from 1260 then raise exception 'time increase'; end if;
 if private.arena_club_adjust_measurement(100,10,false) is distinct from 90 then raise exception 'double captain deduction'; end if;
 if private.arena_club_adjust_measurement(100,150,false) is distinct from 0 then raise exception 'nonnegative cap'; end if;
 if private.arena_club_adjust_measurement(100,0,true) is distinct from 100 then raise exception 'no adjustment'; end if;
end $$;
