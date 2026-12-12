import Link from "next/link";
import {redirect} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {labels,type ApplicationSummary} from "@/lib/eligibility/types";
export const dynamic="force-dynamic";
export default async function AuthorApplications({searchParams}:{searchParams:Promise<{after?:string}>}){
 const account=await getCurrentAccount();if(!account||account.role!=="administrator")redirect("/account");
 const params=await searchParams;const after=params.after&&/^[0-9a-f-]{36}$/i.test(params.after)?params.after:null;
 const client=await createClient(true);const {data,error}=await client.rpc("author_eligibility_workspace",{p_after:after});
 if(error)throw new Error("Unable to load applications");
 const rows=(Array.isArray(data)?data:[]) as ApplicationSummary[];
 const ordered=[...rows].sort((a,b)=>Number(["submitted","under_review"].includes(b.state))-Number(["submitted","under_review"].includes(a.state))||a.display_name.localeCompare(b.display_name));
 return <main className="account-frame space-y-4"><Link href="/account" className="text-sm underline">Back to account</Link><h1 className="text-xl font-semibold">Author applications</h1>
 <section className="management-card">{!rows.length?<p className="text-sm text-neutral-600">No submitted applications on this page.</p>:ordered.map(r=><Link className="management-row hover:underline" href={"/account/author-applications/"+r.author_id} key={r.author_id}><span className="min-w-0 break-words font-medium">{r.display_name}</span><span className="text-sm">{labels[r.state]}{!r.active?" · Account restricted":""}</span></Link>)}</section>
 <div className="flex flex-wrap gap-3">{after&&<Link className="secondary-button" href="/account/author-applications">First page</Link>}{rows.length===50&&<Link className="secondary-button" href={"?after="+rows[rows.length-1].author_id}>Next page</Link>}</div></main>;
}
