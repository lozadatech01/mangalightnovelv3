"use server";
import {revalidatePath} from "next/cache";
import {createClient} from "@/lib/supabase/server";
import {readCurrentAccount} from "@/lib/auth/account";
import type {FormState} from "@/lib/eligibility/types";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function changeEligibility(_previous:FormState,form:FormData):Promise<FormState>{
 const author=String(form.get("author")??"");const operation=String(form.get("operation")??"");const revision=Number(form.get("revision"));const action=String(form.get("action")??"");const evidence=String(form.get("evidence")??"");const note=String(form.get("note")??"");
 if(!uuid.test(author)||!uuid.test(operation)||!Number.isSafeInteger(revision)||revision<0||!["draft","submit","start_review","request_correction","approve","reject","withdraw","restrict"].includes(action)||evidence.length>8000||note.length>4000) return {error:"Check the application details."};
 const client=await createClient();const {data:auth,error:authError}=await client.auth.getUser();
 if(authError||!auth.user||auth.user.is_anonymous||!auth.user.email_confirmed_at)return {error:"Sign in again to continue."};
 const account=await readCurrentAccount(client);
 if(!account||!["author","administrator"].includes(account.role)||(account.role==="author"&&account.id!==author))return {error:"This action is not available."};
 const {error}=await client.rpc("author_eligibility_command",{p_author:author,p_expected:revision,p_operation:operation,p_action:action,p_evidence:evidence,p_note:note});
 if(error)return {error:error.code==="40001"?"The application changed. Refresh and review the latest version.":error.code==="22023"?"Check the required evidence or decision reason.":error.code==="42501"?"This action is no longer available.":"Unable to save. Retry or refresh to check the result."};
 revalidatePath("/account/eligibility");revalidatePath("/account/author-applications");revalidatePath("/account/author-applications/"+author);
 return {notice:"Saved."};
}
