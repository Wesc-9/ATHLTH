-- Run against a disposable migrated database.
do $$ begin
 if private.arena_club_adjust_measurement(100,5,false)<>95 then raise exception 'weight reduction'; end if;
 if private.arena_club_adjust_measurement(1200,5,true)<>1260 then raise exception 'time increase'; end if;
 if private.arena_club_adjust_measurement(100,10,false)<>90 then raise exception 'double captain deduction'; end if;
 if private.arena_club_adjust_measurement(100,150,false)<>0 then raise exception 'nonnegative cap'; end if;
 if private.arena_club_adjust_measurement(100,0,true)<>100 then raise exception 'no adjustment'; end if;
end $$;
