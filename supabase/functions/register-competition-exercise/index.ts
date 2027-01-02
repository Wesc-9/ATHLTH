import { createClient } from "npm:@supabase/supabase-js@2.57.4";

// In-app identity registration only. No third-party dataset or images are
// copied into the repository, and this endpoint never returns a catalog.
// The client supplies a single source identity; the server resolves its
// canonical name from an authoritative source, never from client input.
// Native manifest generated from ExerciseLibraryStore.nativeSeeds.
const native: Record<string,string> = {
  "stair-running": "Stair Running",
  "stair-walking": "Stair Walking",
  "hill-running": "Uphill Running",
  "hill-walking": "Uphill Walking",
  "pogo-jumps": "Pogo Jumps",
  "drop-jump": "Drop Jump",
  "standing-broad-jump": "Standing Broad Jump",
  "skater-jumps": "Skater Jumps",
  "single-leg-hops": "Single-Leg Hops",
  "hurdle-hops": "Hurdle Hops",
  "bounding": "Bounding",
  "medicine-ball-chest-pass": "Medicine Ball Chest Pass",
  "belt-squat": "Belt Squat",
  "pendulum-squat": "Pendulum Squat",
  "safety-bar-squat": "Safety Bar Squat",
  "bayesian-curl": "Bayesian Cable Curl",
  "glute-ham-raise": "Glute-Ham Raise",
  "reverse-hyperextension": "Reverse Hyperextension",
  "seal-row": "Seal Row",
  "meadows-row": "Meadows Row",
  "b-stance-barbell-deadlift": "B-Stance Barbell Deadlift",
  "backward-sled-drag": "Backward Sled Drag",
  "bent-knee-calf-raise": "Standing Bent-Knee Calf Raise",
  "wall-tibialis-raise": "Wall Tibialis Raise",
  "step-down": "Step-Down",
  "a-skip": "A-Skip",
  "b-skip": "B-Skip",
  "ankling": "Ankling",
  "wall-knee-drive": "Wall Knee Drive",
  "straight-leg-bounds": "Straight-Leg Bounds",
  "spanish-squat": "Spanish Squat",
  "assisted-nordic-curl": "Assisted Nordic Curl",
  "short-foot-exercise": "Short Foot Exercise",
  "toe-yoga": "Toe Yoga",
  "push-up-plus": "Push-Up Plus",
  "wall-slide": "Wall Slide",
  "side-lying-external-rotation": "Side-Lying Shoulder External Rotation",
  "star-excursion-balance": "Star Excursion Balance",
  "sit-to-stand": "Sit-to-Stand",
  "lateral-step-up": "Lateral Step-Up",
  "eccentric-heel-drop": "Eccentric Heel Drop",
  "v-ups": "V-ups",
  "weighted-v-ups": "Weighted V-ups",
  "90-degree-crunch": "90-Degree Crunch",
  "hanging-oblique-knee-raise": "Hanging Oblique Knee Raise",
  "trx-pike": "TRX Pike",
  "trx-bosu-pike": "TRX BOSU Pike",
  "strict-toes-to-bar": "Strict Toes-to-Bar",
  "up-down-carry": "Up/Down Carry",
  "reverse-crunch-with-lift": "Reverse Crunch with Lift",
  "short-side-plank": "Short Side Plank",
  "copenhagen-plank-leg-raise": "Copenhagen Plank with Leg Raise",
  "ab-mat-reverse-crunch": "Ab Mat Reverse Crunch",
  "garhammer-raise": "Garhammer Raise",
  "face-away-cable-crunch": "Face-away Cable Crunch",
  "ab-mat-crunch": "Ab Mat Crunch",
  "plank-pull-through": "Plank Pull-through",
  "weighted-decline-crunch": "Weighted Decline Crunch",
  "weighted-plank": "Weighted Plank",
  "iron-grip": "Jerngrep",
  "bench-press": "Bench Press",
  "incline-bench-press": "Incline Bench Press",
  "incline-dumbbell-bench-press": "Incline Dumbbell Bench Press",
  "flat-dumbbell-chest-fly": "Flat Dumbbell Chest Fly",
  "dumbbell-bench-press": "Dumbbell Bench Press",
  "dumbbell-fly": "Dumbbell Fly",
  "push-up": "Push-Up",
  "chest-press-machine": "Chest Press Machine",
  "cable-fly": "Cable Fly",
  "pull-up": "Pull-Up",
  "lat-pulldown": "Lat Pulldown",
  "seated-cable-row": "Seated Cable Row",
  "barbell-row": "Barbell Bent-Over Row",
  "one-arm-dumbbell-row": "One-Arm Dumbbell Row",
  "chest-supported-row": "Chest-Supported Row",
  "back-extension": "Back Extension",
  "overhead-press": "Barbell Overhead Press",
  "dumbbell-shoulder-press": "Dumbbell Shoulder Press",
  "lateral-raise": "Dumbbell Lateral Raise",
  "rear-delt-fly": "Rear Delt Fly",
  "face-pull": "Face Pull",
  "dumbbell-curl": "Dumbbell Biceps Curl",
  "hammer-curl": "Hammer Curl",
  "barbell-curl": "Barbell Curl",
  "triceps-pushdown": "Triceps Pushdown",
  "overhead-triceps-extension": "Overhead Triceps Extension",
  "back-squat": "Barbell Back Squat",
  "front-squat": "Front Squat",
  "goblet-squat": "Goblet Squat",
  "leg-press": "Leg Press",
  "leg-extension": "Leg Extension",
  "bulgarian-split-squat": "Bulgarian Split Squat",
  "walking-lunge": "Walking Lunge",
  "romanian-deadlift": "Romanian Deadlift",
  "deadlift": "Conventional Deadlift",
  "lying-leg-curl": "Lying Leg Curl",
  "seated-leg-curl": "Seated Leg Curl",
  "hip-thrust": "Barbell Hip Thrust",
  "glute-bridge": "Glute Bridge",
  "standing-calf-raise": "Standing Calf Raise",
  "seated-calf-raise": "Seated Calf Raise",
  "six-inch-hold": "Six Inch Hold",
  "tabletop-sit-up": "90 Degree Tabletop Sit-Up",
  "weighted-russian-twist": "Weighted Russian Twist",
  "reverse-crunch": "Reverse Crunch",
  "hanging-leg-raise": "Hanging Leg Raise",
  "ab-wheel-rollout": "Ab Wheel Rollout",
  "hollow-body-hold": "Hollow Body Hold",
  "plank": "Plank",
  "side-plank": "Side Plank",
  "wall-sit": "Wall Sit",
  "dead-bug": "Dead Bug",
  "hanging-knee-raise": "Hanging Knee Raise",
  "cable-crunch": "Cable Crunch",
  "pallof-press": "Pallof Press",
  "russian-twist": "Russian Twist",
  "kettlebell-swing": "Kettlebell Swing",
  "step-up": "Box Step-Up",
  "burpee": "Burpee",
  "mountain-climber": "Mountain Climber",
  "single-leg-romanian-deadlift": "Single-Leg Romanian Deadlift",
  "seated-dumbbell-press": "Seated Dumbbell Press",
  "cable-curl": "Cable Curl",
  "chin-up": "Chin-Up",
  "dumbbell-row": "Dumbbell Row",
  "leg-curl": "Leg Curl",
  "lateral-raise-unspecified": "Lateral Raise",
  "power-clean": "Power Clean",
  "skullcrusher": "Skullcrusher"
};
const fallback: Record<string,{id:string;name:string}> = {
  "athlth:skierg": {
    "id": "c2000000-0000-0000-0000-000000000001",
    "name": "SkiErg"
  },
  "athlth:sled-push": {
    "id": "c2000000-0000-0000-0000-000000000002",
    "name": "Sled Push"
  },
  "athlth:sled-pull": {
    "id": "c2000000-0000-0000-0000-000000000003",
    "name": "Sled Pull"
  },
  "athlth:burpee-broad-jump": {
    "id": "c2000000-0000-0000-0000-000000000004",
    "name": "Burpee Broad Jump"
  },
  "athlth:rowing": {
    "id": "c2000000-0000-0000-0000-000000000005",
    "name": "Rowing"
  },
  "athlth:farmers-carry": {
    "id": "c2000000-0000-0000-0000-000000000006",
    "name": "Farmers Carry"
  },
  "athlth:sandbag-walking-lunge": {
    "id": "c2000000-0000-0000-0000-000000000007",
    "name": "Sandbag Walking Lunge"
  },
  "athlth:wall-ball": {
    "id": "c2000000-0000-0000-0000-000000000008",
    "name": "Wall Ball"
  },
  "athlth:stationary-lunge": {
    "id": "c2000000-0000-0000-0000-000000000009",
    "name": "Stationary Lunge"
  },
  "athlth:hand-release-push-up": {
    "id": "c2000000-0000-0000-0000-000000000010",
    "name": "Hand-Release Push-Up"
  }
};
type RepDBRow = {id:string; name_en:string; category?:string; body_part?:string; equipment?:string};
let cached: {expires:number; entries:Map<string,RepDBRow>} | undefined;
let pending: Promise<Map<string,RepDBRow>> | undefined;
const sourceURL = "https://exercise-dataset.com/exercises.json";
async function sourceEntries(): Promise<Map<string,RepDBRow>> {
  if (cached && Date.now() < cached.expires) return cached.entries;
  if (pending) return pending;
  pending = (async () => {
    const response = await fetch(sourceURL, {signal:AbortSignal.timeout(15000)});
    if (!response.ok) throw new Error("catalog unavailable");
    const data = await response.json();
    if (!Array.isArray(data.exercises) || data.exercises.length < 400 ||
        data.exercises.length > 20000) throw new Error("invalid catalog");
    const entries = new Map<string,RepDBRow>();
    for (const item of data.exercises) {
      if (typeof item.id !== "string" || typeof item.name_en !== "string" ||
          entries.has(item.id)) throw new Error("invalid catalog identity");
      entries.set(item.id,item);
    }
    cached = {expires:Date.now()+30*60*1000,entries};
    return entries;
  })();
  try { return await pending; } finally { pending=undefined; }
}
async function stableID(source: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(source)));
  const hex = Array.from(digest.slice(0,16),x=>x.toString(16).padStart(2,"0")).join("");
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join("-");
}
function isStrength(name:string,category?:string,bodyPart?:string):boolean {
  const title=name.trim().toLowerCase();
  if (["running","run","jogging","jogg","løping","løp","treadmill",
       "treadmill running","treadmill run","running on a treadmill",
       "running (treadmill)","løping på tredemølle","løp på tredemølle","tredemølle",
       "walking","walk","gå","gange","walking on a treadmill",
       "treadmill walking","gå på tredemølle"].includes(title)) return false;
  return ![category,bodyPart].some(x=>typeof x==="string" && x.toLowerCase()==="cardio");
}
// The deployed competition engine currently measures library entries in
// repetitions. Do not let a direct API call bypass the app's timed guard.
function isTimed(name:string,equipment?:string):boolean {
  const normalized=name.normalize("NFD").replace(/[\u0300-\u036f]/g,"").trim().toLowerCase();
  const plankName=normalized.replaceAll("-"," ");
  if (["plank","planke","side plank","sideplanke","weighted plank",
       "plank with weight","planke med vekt"].includes(plankName)) return true;
  if (["six inch hold","six-inch hold","6 inch hold","six inch leg hold","beinhold",
       "hollow hold","hollow body hold","rkc plank","rkc-planke","wall sit","veggsitt","dead hang",
       "l-sit","l sit","isometric hold","fri styrketrening","free strength training"]
      .includes(normalized)) return true;
  const combined=(normalized+" "+(equipment??"").replaceAll("_"," ").toLowerCase());
  return ["rowing machine","rower","concept2 row","ski erg","skierg","treadmill",
    "stationary bike","exercise bike","air bike","assault bike","elliptical","stair climber",
    "stairmaster","battle rope","six inch hold","six-inch hold","6 inch hold","hollow body hold",
    "free strength training","fri styrketrening","l-sit","wall sit","veggsitt","dead hang","hollow hold",
    "isometric hold","90/90 hold","90 90 hold","90/90 stretch hold"]
    .some(keyword=>combined.includes(keyword));
}
function reject(code:string,error:string,status=422) {
  // Log only the reason; never include tokens, account IDs or request content.
  console.warn("competition_registration_rejected",code);
  return json({error,code},status);
}
function json(data:unknown,status=200) {
  return new Response(JSON.stringify(data),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
}
Deno.serve(async request=>{
  if (request.method!=="POST") return json({error:"Method not allowed"},405);
  const auth=request.headers.get("Authorization")??"";
  if (!auth.startsWith("Bearer ")) return json({error:"Sign-in required"},401);
  const url=Deno.env.get("SUPABASE_URL"), key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url||!key) return json({error:"Unavailable"},503);
  const admin=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:{user},error:authError}=await admin.auth.getUser(auth.slice(7).trim());
  if(authError||!user) return json({error:"Sign-in required"},401);
  let body: {id?:string; source?:string; sourceIdentifier?:string; holdOnly?:boolean};
  try {
    const raw=await request.text();
    if(raw.length>2048) return json({error:"Invalid input"},400);
    body=JSON.parse(raw);
  } catch {return json({error:"Invalid input"},400);}
  if(!body||typeof body.id!=="string"||
      !/^[0-9a-f-]{36}$/i.test(body.id)||
      typeof body.sourceIdentifier!=="string"||
      !/^[A-Za-z0-9:_-]{1,200}$/.test(body.sourceIdentifier))
    return json({error:"Invalid identity"},400);
  const sourceID=body.sourceIdentifier;
  let id:string, name:string, slug:string, sourceLabel:string, equipment:string|undefined;
  try {
    if(body.source==="repDB") {
      const row=(await sourceEntries()).get(sourceID);
      if(!row) return reject("source_identity_missing","Exercise not found in source catalog");
      if(!isStrength(row.name_en,row.category,row.body_part))
        return reject("unsupported_activity","Not a strength exercise");
      id=await stableID("repdb:"+sourceID);
      name=row.name_en;
      equipment=row.equipment;
      slug="repdb-competition-"+sourceID;
      sourceLabel="Exercise data by RepDB (repdb.co)";
    } else if(body.source==="athlthCatalog") {
      if(sourceID.startsWith("athlth-native-")) {
        const short=sourceID.slice("athlth-native-".length);
        if(!Object.hasOwn(native,short)) return reject("unknown_native","Unknown native exercise");
        name=native[short]; id=await stableID("athlth-native:"+short); slug=sourceID;
      } else if(Object.hasOwn(fallback,sourceID)) {
        ({id,name}=fallback[sourceID]); slug="athlth-competition-"+id;
      } else return reject("unknown_exercise","Unknown exercise");
      sourceLabel="ATHLTH Native · Competition";
    } else return json({error:"Invalid source"},400);
  } catch {return json({error:"Source catalog unavailable"},503);}
  if(id!==body.id.toLowerCase()||!name.trim()||name.length>240||!isStrength(name))
    return reject("identity_mismatch","Identity mismatch");
  // Static holds use a dedicated measurement contract. Do not register
  // cardio machines or free training as holds, or dynamic reps as holds.
  const normalized=name.normalize("NFD").replace(/[\u0300-\u036f]/g,"").trim().toLowerCase().replaceAll("-"," ");
  const staticHold=["plank","planke","side plank","sideplanke","weighted plank",
    "plank with weight","planke med vekt","short side plank","six inch hold","6 inch hold",
    "six inch leg hold","beinhold","hollow hold","hollow body hold","rkc plank","rkc planke",
    "wall sit","veggsitt","dead hang","l sit","isometric hold","jerngrep","iron grip"].includes(normalized);
  const holdOnly=body.holdOnly===true;
  if(holdOnly ? !staticHold : (staticHold||isTimed(name,equipment)))
    return reject("measurement_type","Exercise requires the correct measurement type");
  // Existing IDs are immutable; an unpublished row is never reactivated.
  const previous=await admin.from("exercise_catalog").select("id,name,is_published,category,competition_hold_only")
    .eq("id",id).maybeSingle();
  if(previous.error) return json({error:"Catalog unavailable"},503);
  if(previous.data) {
    if(!previous.data.is_published||previous.data.competition_hold_only!==holdOnly||
       !["strength","core","strength-endurance","carry","conditioning"].includes(previous.data.category))
      return reject("unavailable_measurement","Exercise not available for competition",409);
    return json({id:previous.data.id,name:previous.data.name});
  }
  const result=await admin.from("exercise_catalog").upsert({
    id,slug,name,category:"strength",source_label:sourceLabel,is_published:true,competition_hold_only:holdOnly
  },{onConflict:"id",ignoreDuplicates:true});
  if(result.error) return json({error:"Could not register exercise"},503);
  const saved=await admin.from("exercise_catalog").select("id,name,is_published,category,competition_hold_only")
    .eq("id",id).maybeSingle();
  if(saved.error||!saved.data?.is_published||saved.data.competition_hold_only!==holdOnly||
    !["strength","core","strength-endurance","carry","conditioning"].includes(saved.data.category))
    return json({error:"Exercise unavailable"},503);
  return json({id:saved.data.id,name:saved.data.name});
});
