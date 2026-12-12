"use server";
import {createClient} from "@/lib/supabase/server";
import {readCurrentAccount} from "@/lib/auth/account";
import {revalidatePath} from "next/cache";
import {redirect} from "next/navigation";
import type {Manifest} from "@/lib/works/types";
const idPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
async function auth(){
 const client=await createClient();const {data,error}=await client.auth.getUser();
 if(error||!data.user||data.user.is_anonymous||!data.user.email_confirmed_at)throw new Error("Sign in again.");
 const account=await readCurrentAccount(client);if(!account||!["author","administrator"].includes(account.role))throw new Error("Action unavailable.");
 return {client,account};
}
export async function newWork(form:FormData){
 const id=String(form.get("id")??"");if(!idPattern.test(id))throw new Error("Invalid work.");
 const {client,account}=await auth();if(account.role!=="author")throw new Error("Action unavailable.");
 const {error}=await client.rpc("ml_work_new",{p_id:id});if(error)throw new Error("Unable to create draft.");
 redirect("/account/works/"+id);
}
export async function reserveAsset(work:string,id:string,mime:string,filename:string,bytes:number){
 try{
 const {client,account}=await auth();if(account.role!=="author"||!idPattern.test(work)||!idPattern.test(id))return {error:"Action unavailable."};
 const {data,error}=await client.rpc("ml_work_asset",{p_work:work,p_asset:id,p_mime:mime,p_filename:filename,p_bytes:bytes});
 if(error||!data)return {error:"Unable to reserve this file. Check its type and size."};
 if(data.ready)return {path:String(data.path),ready:true};
 const {data:signed,error:signError}=await client.storage.from("ml-originals").createSignedUploadUrl(data.path,{upsert:false});
 if(signError||!signed)return {error:"Unable to prepare upload. Retry this file."};
 return {path:String(data.path),token:signed.token,ready:false};
 }catch{return {error:"Unable to prepare upload. Sign in again if needed."};}
}
export async function previewAsset(work:string,id:string){
 try{
 const {client}=await auth();const {data,error}=await client.rpc("ml_work_workspace",{p_work:work});
 if(error||!data)return {error:"File unavailable."};
 const a=(data.assets as {id:string;path:string;ready:boolean;mime:string}[]).find(x=>x.id===id&&x.ready);
 if(!a)return {error:"File unavailable."};
 const {data:signed,error:signError}=await client.storage.from("ml-originals").createSignedUrl(a.path,60);
 if(signError||!signed)return {error:"File unavailable."};
 return {url:signed.signedUrl,mime:a.mime};
 }catch{return {error:"File unavailable."};}
}
export async function workCommand(work:string,revision:number,operation:string,action:string,manifest:Manifest|null,note="",target=""){
 try{
 const {client}=await auth();
 if(!idPattern.test(work)||!idPattern.test(operation)||!Number.isSafeInteger(revision)||revision<0)return {error:"Invalid work action."};
 const {data,error}=await client.rpc("ml_work_command",{p_work:work,p_expected:revision,p_operation:operation,p_action:action,p_manifest:manifest,p_note:note,p_target:target});
 if(error)return {error:error.code==="40001"?"The work changed. Refresh before continuing.":error.code==="22023"?"Check the required details, file types, upload completion and review reason.":error.code==="42501"?"This action is unavailable for your current eligibility or work status.":"Unable to save. Retry the same action."};
 revalidatePath("/account/works");revalidatePath("/account/works/"+work);
 return {revision:Number(data.revision),state:String(data.state)};
 }catch{return {error:"Unable to save. Sign in again if needed."};}
}
