"use server";
import {createClient} from "@/lib/supabase/server";
import {readCurrentAccount} from "@/lib/auth/account";
import {redirect} from "next/navigation";
import {revalidatePath} from "next/cache";
import type {Quote} from "@/lib/requests/types";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
async function session(){const client=await createClient();const {data,error}=await client.auth.getUser();if(error||!data.user||data.user.is_anonymous||!data.user.email_confirmed_at)throw new Error("Sign in again.");const account=await readCurrentAccount(client);if(!account||!["administrator","publisher"].includes(account.role))throw new Error("Not authorized.");return {client,account};}
export async function openRequest(_state:{error?:string},form:FormData):Promise<{error?:string}>{
 let id=String(form.get("id")??"");try{const {client,account}=await session();const publisher=account.role==="publisher"?account.id:String(form.get("publisher")??"");if(!uuid.test(id)||!uuid.test(publisher))return {error:"Select a publisher."};const {error}=await client.rpc("ml_inquiry_open",{p_id:id,p_publisher:publisher,p_medium:String(form.get("medium")??""),p_subject:String(form.get("subject")??""),p_scope:String(form.get("scope")??"")});if(error)return {error:"Unable to open inquiry. Check the details and supplier access."};}catch{return {error:"Unable to open inquiry. Sign in again if needed."};}redirect("/account/requests/"+id);
}
export async function requestCommand(id:string,revision:number,operation:string,action:string,quote:Quote|null,note:string){
 try{const {client}=await session();if(!uuid.test(id)||!uuid.test(operation)||!Number.isSafeInteger(revision)||revision<0)return {error:"Invalid request."};const {error}=await client.rpc("ml_inquiry_command",{p_inquiry:id,p_expected:revision,p_operation:operation,p_action:action,p_quote:quote,p_note:note});if(error)return {error:error.code==="40001"?"The inquiry changed. Refresh and review the latest terms.":error.code==="22023"||error.code==="22007"||error.code==="22008"?"Check quotation scope, dates, amounts and required fields.":error.code==="42501"?"This action is no longer available.":"Unable to save. Retry the same action."};revalidatePath("/account/requests");revalidatePath("/account/requests/"+id);return {ok:true};}catch{return {error:"Unable to save. Sign in again if needed."};}
}
