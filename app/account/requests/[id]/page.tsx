import Link from "next/link";
import {redirect,notFound} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import type {Inquiry} from "@/lib/requests/types";
import {Negotiation} from "./negotiation";
import {AcquisitionPanel} from "./acquisition-panel";
export const dynamic="force-dynamic";
export default async function RequestPage({params}:{params:Promise<{id:string}>}){
 const a=await getCurrentAccount();if(!a||!["administrator","publisher"].includes(a.role))redirect("/account");const {id}=await params;if(!/^[0-9a-f-]{36}$/i.test(id))notFound();const c=await createClient(true);
 const {data,error}=await c.rpc("ml_inquiry_workspace",{p_id:id});if(error?.code==="42501")notFound();if(error||!data)throw new Error("Unable to load inquiry");
 const {data:acquisition, error:acquisitionError}=await c.rpc("ml_acquisition_workspace",{p_inquiry:id});
 return <main className="account-frame space-y-4"><Link className="text-sm underline" href="/account/requests">Back to requests</Link><Negotiation key={id+":"+data.revision} request={data as Inquiry}/>{!acquisitionError&&acquisition&&<AcquisitionPanel inquiry={id} role={a.role} negotiationState={String(data.state)} expired={Boolean(data.expired)} workspace={acquisition}/>}</main>;
}
