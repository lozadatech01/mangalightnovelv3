import Link from "next/link";
import {redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {newWork} from "@/app/actions/works";
import {labels,type Summary} from "@/lib/works/types";
export const dynamic="force-dynamic";
export default async function Works({searchParams}:{searchParams:Promise<{after?:string}>}){
 const account=await getCurrentAccount();if(!account||!["author","administrator"].includes(account.role))redirect("/account");
 const {after}=await searchParams;const client=await createClient(true);const {data,error}=await client.rpc("ml_work_workspace",{p_after:after&&/^[0-9a-f-]{36}$/i.test(after)?after:null});if(error)throw new Error("Unable to load works");
 const rows=(data??[]) as Summary[];const author=account.role==="author";
 return <main className="account-frame space-y-4"><Link href="/account" className="text-sm underline">Back to account</Link><div className="flex flex-wrap justify-between items-center gap-3"><h1 className="text-xl font-semibold">{author?"My Works":"Work submissions"}</h1>{author&&<form action={newWork}><input type="hidden" name="id" value={randomUUID()}/><button className="primary-button">New work</button></form>}</div>
 <section className="management-card">{rows.length?rows.map(r=><Link className="management-row hover:underline" key={r.id} href={"/account/works/"+r.id}><div className="min-w-0"><p className="font-semibold break-words">{r.title||"Untitled work"}</p>{!author&&<p className="text-sm">{r.author}</p>}</div><span className="text-sm">{labels[r.state]}</span></Link>):<p className="text-sm text-neutral-600">{author?"No works yet.":"No submitted works."}</p>}</section><div className="flex gap-2">{after&&<Link className="secondary-button" href="/account/works">First page</Link>}{rows.length===50&&<Link className="secondary-button" href={"?after="+rows[49].id}>Next page</Link>}</div></main>;
}
