import { serve } from "https://deno.land/std@0.190.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { Resend } from "npm:resend@4.0.0";
import { z } from "npm:zod@3.23.8";
import { escapeHtml as esc, safeOrigin } from "../_shared/origins.ts";

const Body = z.object({
  student_id: z.string().uuid(),
  school_id: z.string().uuid(),
  parent_email: z.string().trim().toLowerCase().email().max(255),
  parent_name: z.string().trim().max(150).optional().nullable(),
  student_name: z.string().trim().min(1).max(200),
});
const oneLine = (s: string) => s.replace(/[\r\n]+/g, " ");

const resend = new Resend(Deno.env.get("RESEND_API_KEY"));

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function generatePassword(): string {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789";
  const array = new Uint32Array(10);
  crypto.getRandomValues(array);
  return Array.from(array, (v) => chars[v % chars.length]).join("");
}

const handler = async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    
    const supabaseAdmin = createClient(supabaseUrl, supabaseServiceKey, {
      auth: { autoRefreshToken: false, persistSession: false }
    });

    // Verify caller is authenticated
    const authHeader = req.headers.get("authorization");
    if (!authHeader) {
      return new Response(
        JSON.stringify({ error: "Non autorisé" }),
        { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    const { data: { user: caller }, error: authError } = await supabaseAdmin.auth.getUser(
      authHeader.replace("Bearer ", "")
    );

    if (authError || !caller) {
      return new Response(
        JSON.stringify({ error: "Token invalide" }),
        { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    const parsed = Body.safeParse(await req.json().catch(() => null));
    if (!parsed.success) {
      return new Response(
        JSON.stringify({ error: "Données invalides", details: parsed.error.flatten().fieldErrors }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }
    const { student_id, parent_email, student_name, school_id } = parsed.data;
    const parent_name = parsed.data.parent_name || "";

    // Authorization: caller must be an admin AND belong to the target school
    const { data: isAdmin } = await supabaseAdmin.rpc('is_school_admin', {
      p_school_id: school_id, p_user_id: caller.id
    });
    if (!isAdmin) {
      return new Response(
        JSON.stringify({ error: "Forbidden: admin only" }),
        { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }
    const { data: callerProfile } = await supabaseAdmin
      .from('profiles').select('school_id').eq('user_id', caller.id).maybeSingle();
    if (!callerProfile || callerProfile.school_id !== school_id) {
      return new Response(
        JSON.stringify({ error: "Forbidden: school mismatch" }),
        { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }
    // Verify the student really belongs to that school
    const { data: studentRow } = await supabaseAdmin
      .from('students').select('school_id').eq('id', student_id).maybeSingle();
    if (!studentRow || studentRow.school_id !== school_id) {
      return new Response(
        JSON.stringify({ error: "Student does not belong to this school" }),
        { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // The school name shown in the email comes from the database, never from the request.
    const { data: schoolRow } = await supabaseAdmin
      .from('schools').select('name').eq('id', school_id).maybeSingle();
    const school_name = schoolRow?.name || "votre école";

    // Check if user already exists — direct lookup (no pagination issues)
    let existingUser: { id: string } | null = null;
    try {
      const { data: lookup } = await (supabaseAdmin.auth.admin as any).getUserByEmail(parent_email);
      if (lookup?.user) existingUser = { id: lookup.user.id };
    } catch (_e) {
      // Fallback: search via paginated listUsers using email filter if supported
      const { data: list } = await supabaseAdmin.auth.admin.listUsers({ page: 1, perPage: 200 } as any);
      const found = list?.users?.find((u: any) => u.email === parent_email);
      if (found) existingUser = { id: found.id };
    }

    let parentUserId: string;
    let tempPassword: string | null = null;
    let isNewUser = false;

    if (existingUser) {
      parentUserId = existingUser.id;
    } else {
      // Generate temporary password
      tempPassword = generatePassword();
      isNewUser = true;

      // Create parent user account
      const { data: newUser, error: createError } = await supabaseAdmin.auth.admin.createUser({
        email: parent_email,
        password: tempPassword,
        email_confirm: true,
        user_metadata: {
          full_name: parent_name || `Parent de ${student_name}`,
          user_type: "parent",
        }
      });

      if (createError) {
        console.error("Error creating parent user:", createError);
        return new Response(
          JSON.stringify({ error: "Impossible de créer le compte parent" }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      parentUserId = newUser.user.id;

      // Create parent profile
      const { error: profileError } = await supabaseAdmin
        .from("profiles")
        .insert({
          id: parentUserId,
          user_id: parentUserId,
          full_name: parent_name || `Parent de ${student_name}`,
          user_type: "parent",
          school_id: school_id,
        });

      if (profileError) {
        console.error("Error creating profile:", profileError);
      }

      // Assign parent role
      const { error: roleError } = await supabaseAdmin
        .from("user_roles")
        .insert({
          user_id: parentUserId,
          role: "parent",
        });

      if (roleError) {
        console.error("Error assigning role:", roleError);
      }
    }

    // Update student with parent_user_id if column exists
    const { error: updateStudentError } = await supabaseAdmin
      .from("students")
      .update({ parent_user_id: parentUserId })
      .eq("id", student_id)
      .eq("school_id", school_id);

    if (updateStudentError) {
    }

    // Send welcome email with a single-use activation link (never the password)
    let activationLink: string | null = null;
    if (isNewUser) {
      const origin = safeOrigin(req.headers.get("origin"));
      const { data: linkData, error: linkError } = await supabaseAdmin.auth.admin.generateLink({
        type: "recovery",
        email: parent_email,
        options: { redirectTo: `${origin}/set-password` },
      });
      if (linkError) console.error("Error creating activation link:", linkError.message);
      activationLink = linkData?.properties?.action_link ?? null;
    }
    if (isNewUser && activationLink && resend) {
      const portalUrl = activationLink;
      
      const emailHtml = `
        <!DOCTYPE html>
        <html>
          <head>
            <meta charset="utf-8">
            <style>
              body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, 'Helvetica Neue', Arial, sans-serif; line-height: 1.6; color: #333; }
              .container { max-width: 600px; margin: 0 auto; padding: 20px; }
              .header { background: linear-gradient(135deg, #667eea 0%, #764ba2 100%); color: white; padding: 30px; text-align: center; border-radius: 10px 10px 0 0; }
              .content { background: #ffffff; padding: 30px; border: 1px solid #e0e0e0; border-top: none; }
              .credentials { background: #f8f9fa; padding: 20px; border-radius: 8px; margin: 20px 0; border-left: 4px solid #667eea; }
              .button { display: inline-block; background: #667eea; color: white; padding: 15px 30px; text-decoration: none; border-radius: 5px; font-weight: bold; margin: 20px 0; }
              .footer { text-align: center; margin-top: 20px; color: #888; font-size: 12px; padding: 20px; }
              .warning { background: #fff3cd; border: 1px solid #ffc107; padding: 15px; border-radius: 8px; margin-top: 20px; }
            </style>
          </head>
          <body>
            <div class="container">
              <div class="header">
                <h1>🎓 EvalScol Africa</h1>
                <p style="margin: 0; opacity: 0.9;">Portail Parent</p>
              </div>
              <div class="content">
                <h2>Bienvenue sur le Portail Parent !</h2>
                <p>Cher(e) <strong>${esc(parent_name || "Parent")}</strong>,</p>
                <p>L'école <strong>${esc(school_name)}</strong> vous donne accès au portail parent EvalScol pour suivre la scolarité de <strong>${esc(student_name)}</strong>.</p>
                
                <div class="credentials">
                  <h3 style="margin-top: 0;">📋 Votre identifiant</h3>
                  <p><strong>Email :</strong> ${esc(parent_email)}</p>
                  <p>Cliquez sur le bouton ci-dessous pour choisir votre mot de passe et activer votre compte.</p>
                </div>

                <div style="text-align: center;">
                  <a href="${esc(portalUrl)}" class="button">
                    🔑 Activer mon compte
                  </a>
                </div>

                <div class="warning">
                  <strong>⚠️ Important :</strong> Ce lien est personnel et ne fonctionne qu'une seule fois. S'il a expiré, utilisez « Mot de passe oublié » sur la page de connexion.
                </div>

                <h3>Que pouvez-vous faire sur le portail ?</h3>
                <ul>
                  <li>📊 Consulter les notes et bulletins</li>
                  <li>📅 Voir l'emploi du temps</li>
                  <li>📝 Suivre les absences</li>
                  <li>💳 Payer les frais de scolarité en ligne</li>
                  <li>📱 Recevoir des notifications importantes</li>
                </ul>
              </div>
              <div class="footer">
                <p>© ${new Date().getFullYear()} EvalScol Africa - Plateforme de gestion scolaire</p>
                <p>📞 Support: +225 0101821329 | 📧 support@siteteck.com</p>
                <p style="font-size: 11px; color: #999;">Cet email a été envoyé automatiquement. Merci de ne pas y répondre directement.</p>
              </div>
            </div>
          </body>
        </html>
      `;

      try {
        const { error: emailError } = await resend.emails.send({
          from: "EvalScol Africa <support@siteteck.com>",
          to: [parent_email],
          subject: oneLine(`🎓 Accès Portail Parent - ${student_name} - ${school_name}`),
          html: emailHtml,
        });

        if (emailError) {
          console.error("Error sending email:", emailError);
        } else {
        }
      } catch (emailErr) {
        console.error("Failed to send email:", emailErr);
      }
    }

    return new Response(
      JSON.stringify({
        success: true,
        parent_user_id: parentUserId,
        is_new_user: isNewUser,
        email_sent: isNewUser && !!activationLink,
        message: isNewUser 
          ? "Compte parent créé et lien d'activation envoyé par email" 
          : "Parent déjà inscrit, liaison avec l'élève effectuée"
      }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );

  } catch (error: any) {
    console.error("Error in create-parent-account:", error);
    return new Response(
      JSON.stringify({ error: "Erreur interne du serveur" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
};

serve(handler);
