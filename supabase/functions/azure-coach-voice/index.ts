// Retired endpoint retained only for older installed clients.
// No provider credentials, text processing, or outbound requests.
Deno.serve(() => new Response(JSON.stringify({ code: "NOT_AVAILABLE", message: "Voice service retired. Use installed system speech." }), {
  status: 410,
  headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
}));
