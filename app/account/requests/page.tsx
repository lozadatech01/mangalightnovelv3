import Link from "next/link";
import {redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {labels,mediumLabel,type Workspace} from "@/lib/requests/types";
import {NewRequest} from "./new-request";
export const dynamic="force-dynamic";
export default async function Requests({searchParams}:{searchParams:Promise<{after?:string}>}){
 const a=await getCurrentAccount();if(!a||!["administrator","publisher"].includes(a.role))redirect("/account");
 const {after}=await searchParams;const client=await createClient(true);const {data,error}=await client.rpc("ml_inquiry_workspace",{p_after:after&&/^[0-9a-f-]{36}$/i.test(after)?after:null});if(error)throw new Error("Unable to load requests");const w=data as Workspace;const admin=a.role==="administrator";
 return <main className="account-frame space-y-4"><Link className="text-sm underline" href="/account">Back to account</Link><h1 className="text-xl font-semibold">{admin?"Publisher requests":"Requests"}</h1><NewRequest id={randomUUID()} admin={admin} publishers={w.publishers}/><section className="management-card">{w.rows.length?w.rows.map(r=><Link className="management-row hover:underline" key={r.id} href={"/account/requests/"+r.id}><div className="min-w-0"><p className="font-semibold break-words">{r.subject}</p><p className="text-sm">{mediumLabel(r.medium)}{admin?" · "+r.publisher:""}</p></div><span className="text-sm">{labels[r.state]}</span></Link>):<p className="text-sm text-neutral-600">No inquiries yet.</p>}</section><div className="flex gap-2">{after&&<Link className="secondary-button" href="/account/requests">First page</Link>}{w.rows.length===50&&<Link className="secondary-button" href={"?after="+w.rows[49].id}>Next page</Link>}</div></main>;
}
