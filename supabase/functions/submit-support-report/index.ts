import { createClient } from "npm:@supabase/supabase-js@2.57.4";

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" }
});
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const str = (value: unknown, max: number) => typeof value === "string" ? value.trim().slice(0, max) : "";
const fields = "id,created_at,kind,subject,message,username,reply_email,app_version,build,device,os_version,diagnostic,diagnostic_received_at,status,notification_status";
Deno.serve(async (req) => {
  if (req.method !== "POST") return json({error:"Method not allowed"},405);
  const token = req.headers.get("Authorization");
  if (!token?.startsWith("Bearer ")) return json({error:"Sign-in required"},401);
  const url = Deno.env.get("SUPABASE_URL"), key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) return json({error:"Service unavailable"},503);
  const db = createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:{user},error:authError} = await db.auth.getUser(token.slice(7));
  if (authError || !user || user.is_anonymous) return json({error:"Invalid session"},401);
  let input: Record<string,unknown>;
  try {
    const raw=await req.text();
    if (new TextEncoder().encode(raw).length>140000) return json({error:"Request too large"},413);
    input=JSON.parse(raw);
    if (!input || typeof input!=="object" || Array.isArray(input)) return json({error:"Invalid request"},400);
  } catch { return json({error:"Invalid request"},400); }
  const action = input.action ?? "submit";
  if (action==="list" || action==="update") {
    const {data:role,error}=await db.from("account_roles").select("role").eq("user_id",user.id).maybeSingle();
    if (error || !["owner","admin"].includes(role?.role ?? "")) return json({error:"Forbidden"},403);
    if (action==="list") {
      const offset=typeof input.offset==="number" && Number.isInteger(input.offset) ? Math.max(0,Math.min(input.offset,10000)):0;
      const {data,error}=await db.from("athlth_support_reports").select(fields).order("created_at",{ascending:false}).order("id",{ascending:false}).range(offset,offset+24);
      return error ? json({error:"Unable to load reports"},503) : json({reports:data??[]});
    }
    if (typeof input.id!=="string" || !uuid.test(input.id) || !["new","reviewing","resolved"].includes(String(input.status))) return json({error:"Invalid status"},422);
    const {data,error}=await db.from("athlth_support_reports").update({status:input.status}).eq("id",input.id).select("id").maybeSingle();
    return error || !data ? json({error:"Unable to update report"},503):json({updated:true});
  }
  if (action!=="submit") return json({error:"Invalid action"},400);
  if (typeof input.expected_user_id !== "string" || input.expected_user_id.toLowerCase() !== user.id.toLowerCase()) return json({error:"Account changed"},403);
  const requestID=str(input.request_id,36);
  if (!uuid.test(requestID)) return json({error:"Invalid request ID"},422);
  const {data:existing,error:lookupError}=await db.from("athlth_support_reports").select("id,notification_status").eq("user_id",user.id).eq("request_id",requestID).maybeSingle();
  if (lookupError) return json({error:"Service unavailable"},503);
  if (existing) return json({stored:true,id:existing.id,notification_status:existing.notification_status});
  const kind=String(input.kind ?? "feedback"),subject=str(input.subject,121),message=str(input.message,5001);
  if (!["feedback","crash","performance"].includes(kind)||subject.length<4||subject.length>120||message.length<12||message.length>5000) return json({error:"Invalid report"},422);
  const diagnostic=typeof input.diagnostic==="string"?input.diagnostic:null;
  if (diagnostic && new TextEncoder().encode(diagnostic).length>65536) return json({error:"Diagnostic too large"},422);
  const diagnosticDate=typeof input.diagnostic_received_at==="string" && Number.isFinite(Date.parse(input.diagnostic_received_at))?new Date(input.diagnostic_received_at).toISOString():null;
  const {count,error:rateError}=await db.from("athlth_support_reports").select("id",{count:"exact",head:true}).eq("user_id",user.id).gte("created_at",new Date(Date.now()-3600000).toISOString());
  if (rateError) return json({error:"Service unavailable"},503);
  if ((count??0)>=5) return json({error:"Too many reports"},429);
  const {data:profile,error:profileError}=await db.from("profiles").select("username").eq("id",user.id).maybeSingle();
  if (profileError) return json({error:"Service unavailable"},503);
  const {data:report,error:insertError}=await db.from("athlth_support_reports").insert({
    user_id:user.id,request_id:requestID,kind,subject:subject.replace(/[\r\n\u0000-\u001f\u007f]/g," "),message,
    username:str(profile?.username,120)||"unknown",reply_email:input.allow_reply===true?user.email??null:null,
    app_version:str(input.app_version,64),build:str(input.build,64),device:str(input.device,100),os_version:str(input.os_version,100),
    diagnostic,diagnostic_received_at:diagnostic?diagnosticDate:null
  }).select("id").single();
  if (insertError || !report) {
    const {data:retry}=await db.from("athlth_support_reports").select("id,notification_status").eq("user_id",user.id).eq("request_id",requestID).maybeSingle();
    return retry?json({stored:true,id:retry.id,notification_status:retry.notification_status}):json({error:"Could not store report"},503);
  }
  // Report is durable before attempting email. No sensitive user content is emailed.
  const resend=Deno.env.get("RESEND_API_KEY"),sender=Deno.env.get("SUPPORT_FROM_EMAIL");
  let notification_status="not_configured",provider_id:string|null=null;
  if(resend&&sender){
    notification_status="failed";
    try{
      const response=await fetch("https://api.resend.com/emails",{
        method:"POST",headers:{"Authorization":"Bearer "+resend,"Content-Type":"application/json","Idempotency-Key":report.id},
        body:JSON.stringify({from:sender,to:["contact@athlth.com"],subject:"[ATHLTH] New "+kind+" report",
          text:"A new report is stored in ATHLTH Control Center.\nReport ID: "+report.id+"\nOpen the Reports section to review it."}),
        signal:AbortSignal.timeout(8000)
      });
      const receipt=await response.json();
      if(response.ok&&typeof receipt.id==="string"){notification_status="accepted";provider_id=receipt.id;}
    }catch{/* report remains stored */}
  }
  await db.from("athlth_support_reports").update({notification_status,provider_id}).eq("id",report.id);
  return json({stored:true,id:report.id,notification_status});
});
