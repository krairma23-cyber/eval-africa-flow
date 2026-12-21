import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.57.4";
import { z } from "https://deno.land/x/zod@v3.22.4/mod.ts";
import { ownsPaymentReference } from "../_shared/payref.ts";

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const VerifySchema = z.object({
  reference: z.string()
    .min(10, "Reference too short")
    .max(100, "Reference too long")
    .regex(/^[a-zA-Z0-9_-]+$/, "Invalid reference format"),
});

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response(null, { headers: corsHeaders });
  }

  try {
    // Require authenticated user
    const authHeader = req.headers.get('Authorization');
    if (!authHeader) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        status: 401, headers: { ...corsHeaders, 'Content-Type': 'application/json' }
      });
    }
    const supabaseAuth = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
    );
    const { data: { user }, error: authErr } = await supabaseAuth.auth.getUser(
      authHeader.replace('Bearer ', '')
    );
    if (authErr || !user) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        status: 401, headers: { ...corsHeaders, 'Content-Type': 'application/json' }
      });
    }

    const paystackSecretKey = Deno.env.get('PAYSTACK_SECRET_KEY');
    if (!paystackSecretKey) {
      throw new Error('PAYSTACK_SECRET_KEY not configured');
    }

    let validated;
    try {
      const body = await req.json();
      validated = VerifySchema.parse(body);
    } catch (validationError) {
      return new Response(
        JSON.stringify({
          error: 'Invalid request data',
          details: validationError instanceof z.ZodError
            ? validationError.errors.map(e => e.message).join(', ')
            : 'Validation failed',
        }),
        { status: 400, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
      );
    }

    const { reference } = validated;

    // Only the account that started this payment may ask about it (checked before contacting Paystack).
    if (!(await ownsPaymentReference(reference, user.id))) {
      return new Response(JSON.stringify({ error: 'Payment not found' }), {
        status: 404, headers: { ...corsHeaders, 'Content-Type': 'application/json' }
      });
    }

    const paystackResponse = await fetch(
      `https://api.paystack.co/transaction/verify/${encodeURIComponent(reference)}`,
      {
        method: 'GET',
        headers: { 'Authorization': `Bearer ${paystackSecretKey}` },
      }
    );

    const paystackData = await paystackResponse.json();

    if (!paystackResponse.ok) {
      console.error('[paystack-verify] Verification failed');
      return new Response(
        JSON.stringify({
          error: 'Payment verification failed',
        }),
        { status: paystackResponse.status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
      );
    }

    // Only the person who paid (or whose account started the payment) may see it.
    const md = paystackData.data?.metadata || {};
    const payerEmail = String(paystackData.data?.customer?.email || '').toLowerCase();
    const me = String(user.email || '').toLowerCase();
    const owns = md.user_id === user.id || md.initiated_by === user.id || (!!me && payerEmail === me);
    if (!owns) {
      return new Response(JSON.stringify({ error: 'Payment not found' }), {
        status: 404, headers: { ...corsHeaders, 'Content-Type': 'application/json' }
      });
    }

    return new Response(
      JSON.stringify({
        success: true,
        status: paystackData.data.status,
        amount: paystackData.data.amount / 100,
        plan_id: md.plan_id ?? null,
        student_id: md.student_id ?? null,
        paid_at: paystackData.data.paid_at,
      }),
      { status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
    );
  } catch (error) {
    console.error('[paystack-verify] Internal error');
    return new Response(
      JSON.stringify({ error: 'Internal server error' }),
      { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } }
    );
  }
});
