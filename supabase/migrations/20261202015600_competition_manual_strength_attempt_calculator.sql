-- Private calculation only. This does not attest physical performance,
-- expose raw attempt data, or enable publishing custom competition rules.
create or replace function private.athlth_manual_strength_best_attempt(p_rule jsonb,p_attempts jsonb)
returns numeric language plpgsql immutable set search_path='' as $$
declare
 measure text; mode text; basis text; max_attempts integer; required_reps integer;
 limit_seconds numeric; agreed_weight numeric; a jsonb; s jsonb;
 reps numeric; kg numeric; seconds numeric; mass numeric;
 value numeric; best numeric; set_reps numeric; set_kg numeric; fixed_load boolean;
begin
 if jsonb_typeof(p_rule) is distinct from 'object' or
    jsonb_typeof(p_attempts) is distinct from 'array' then return null; end if;
 measure:=p_rule->>'measure';
 mode:=case when measure='repsAtWeight' then 'shared' else coalesce(p_rule->>'loadMode','individual') end;
 basis:=coalesce(p_rule->>'loadBasis','totalKilograms');
 max_attempts:=coalesce((p_rule->>'attempts')::integer,1);
 required_reps:=coalesce((p_rule->>'repetitions')::integer,10);
 limit_seconds:=coalesce((p_rule->>'durationSeconds')::numeric,1800);
 agreed_weight:=coalesce((p_rule->>'kilograms')::numeric,60);
 if p_rule->>'activity' is distinct from 'strength' or
    nullif(p_rule->>'libraryID','') is null or
    measure is null or measure not in ('heaviest','heaviestForReps','mostReps','repsAtWeight','repsInTime','volume','relativeStrength','holdTime','fastestReps')
    or mode not in ('shared','bodyweight','individual')
    or basis not in ('totalKilograms','kilogramsPerHand','machineStackKilograms')
    or max_attempts not between 1 and 10 or required_reps not between 1 and 1000
    or limit_seconds not between 1 and 86400 or agreed_weight not between 0.1 and 1000
    or jsonb_array_length(p_attempts) not between 1 and max_attempts then return null; end if;
 -- The source identity must be a UUID; the future submission endpoint must
 -- additionally match it against the locked competition candidate.
 perform (p_rule->>'libraryID')::uuid;
 fixed_load:=measure in ('mostReps','repsAtWeight','repsInTime','holdTime','fastestReps','volume');
 for a in select x.value from jsonb_array_elements(p_attempts) x loop
   if jsonb_typeof(a) is distinct from 'object' then return null; end if;
   if exists(select 1 from jsonb_each(a) x where x.key in ('repetitions','kilograms','seconds','bodyMassKG')
       and jsonb_typeof(x.value) not in ('number','null')) then return null; end if;
   reps:=(a->>'repetitions')::numeric; kg:=(a->>'kilograms')::numeric;
   seconds:=(a->>'seconds')::numeric; mass:=(a->>'bodyMassKG')::numeric;
   if (reps is not null and (reps not between 0 and 100000 or trunc(reps)<>reps))
      or (kg is not null and kg not between 0 and 1000)
      or (seconds is not null and (seconds<=0 or seconds>86400))
      or (mass is not null and mass not between 20 and 500) then return null; end if;
   if (kg is not null or a->'volumeSets' is not null) and
      coalesce(a->>'loadBasis','totalKilograms')<>basis then return null; end if;
   if fixed_load and measure<>'volume' and
      ((mode='shared' and (kg is null or abs(kg-agreed_weight)>0.000001))
        or (mode='bodyweight' and kg is distinct from 0)) then return null; end if;
   value:=null;
   case measure
    when 'heaviest' then if reps>=1 then value:=kg; end if;
    when 'heaviestForReps' then if reps>=required_reps then value:=kg; end if;
    when 'mostReps' then value:=reps;
    when 'repsAtWeight' then value:=reps;
    when 'repsInTime' then if seconds<=limit_seconds then value:=reps; end if;
    when 'fastestReps' then if reps=required_reps then value:=seconds; end if;
    when 'holdTime' then value:=seconds;
    when 'relativeStrength' then if reps>=1 and mass>0 then value:=kg/mass; end if;
    when 'volume' then
      if jsonb_typeof(a->'volumeSets') is distinct from 'array' then return null; end if;
      if jsonb_array_length(a->'volumeSets') not between 1 and 100 then return null; end if;
      value:=0;
      for s in select x.value from jsonb_array_elements(a->'volumeSets') x loop
        if jsonb_typeof(s->'repetitions') is distinct from 'number' or
           jsonb_typeof(s->'kilograms') is distinct from 'number' then return null; end if;
        set_reps:=(s->>'repetitions')::numeric; set_kg:=(s->>'kilograms')::numeric;
        if set_reps not between 1 and 100000 or trunc(set_reps)<>set_reps or set_kg not between 0 and 1000
           or (mode='shared' and abs(set_kg-agreed_weight)>0.000001)
           or (mode='bodyweight' and set_kg<>0) then return null; end if;
        value:=value+set_reps*set_kg*case when basis='kilogramsPerHand' then 2 else 1 end;
      end loop;
   end case;
   if value is null or value<=0 or value>100000000 then return null; end if;
   best:=case when best is null then value when measure='fastestReps' then least(best,value) else greatest(best,value) end;
 end loop;
 return best;
exception when invalid_text_representation or numeric_value_out_of_range or division_by_zero then
 return null;
end;
$$;
revoke all on function private.athlth_manual_strength_best_attempt(jsonb,jsonb) from public,anon,authenticated;

-- Migration-time contract checks; no athlete data or new scores are written.
do $$
declare r jsonb:='{"activity":"strength","libraryID":"00000000-0000-0000-0000-000000000001","measure":"repsAtWeight","kilograms":60,"attempts":2}'::jsonb;
begin
 if private.athlth_manual_strength_best_attempt(r,'[{"repetitions":8,"kilograms":60},{"repetitions":10,"kilograms":60}]') is distinct from 10 then raise exception 'best reps contract'; end if;
 if private.athlth_manual_strength_best_attempt(r,'[{"repetitions":20,"kilograms":40}]') is not null then raise exception 'wrong load accepted'; end if;
 if private.athlth_manual_strength_best_attempt(r,'[{"repetitions":20}]') is not null then raise exception 'missing load accepted'; end if;
 if private.athlth_manual_strength_best_attempt(r,'[{"repetitions":1,"kilograms":60},{"repetitions":2,"kilograms":60},{"repetitions":3,"kilograms":60}]') is not null then raise exception 'too many attempts'; end if;
 r:=r||'{"measure":"fastestReps","repetitions":10,"loadMode":"shared"}'::jsonb;
 if private.athlth_manual_strength_best_attempt(r,'[{"repetitions":10,"kilograms":60,"seconds":21},{"repetitions":10,"kilograms":60,"seconds":30}]') is distinct from 21 then raise exception 'fastest time contract'; end if;
 r:=r||'{"measure":"repsInTime","durationSeconds":60}'::jsonb;
 if private.athlth_manual_strength_best_attempt(r,'[{"repetitions":12,"kilograms":60,"seconds":61}]') is not null then raise exception 'time limit bypass'; end if;
 r:=r||'{"measure":"volume","loadBasis":"kilogramsPerHand","loadMode":"individual"}'::jsonb;
 if private.athlth_manual_strength_best_attempt(r,'[{"loadBasis":"kilogramsPerHand","volumeSets":[{"repetitions":10,"kilograms":20},{"repetitions":8,"kilograms":20}]}]') is distinct from 720 then raise exception 'volume basis contract'; end if;
 r:=r||'{"measure":"holdTime","loadMode":"bodyweight","loadBasis":"totalKilograms"}'::jsonb;
 if private.athlth_manual_strength_best_attempt(r,'[{"kilograms":0,"seconds":45}]') is distinct from 45 then raise exception 'hold contract'; end if;
 r:=r||'{"measure":"relativeStrength"}'::jsonb;
 if private.athlth_manual_strength_best_attempt(r,'[{"repetitions":1,"kilograms":120,"bodyMassKG":80}]') is distinct from 1.5 then raise exception 'relative strength contract'; end if;
 r:=r||'{"measure":"heaviestForReps","repetitions":5}'::jsonb;
 if private.athlth_manual_strength_best_attempt(r,'[{"repetitions":4,"kilograms":100}]') is not null then raise exception 'minimum reps bypass'; end if;
end;
$$;
