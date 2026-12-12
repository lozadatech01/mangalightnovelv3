import Link from "next/link";
import {redirect,notFound} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {labels,reviewable,type Application} from "@/lib/eligibility/types";
import {ApplicationHistory,EligibilityForm} from "../../eligibility-components";
export const dynamic="force-dynamic";
export default async function ReviewPage({params}:{params:Promise<{id:string}>}){
 const account=await getCurrentAccount();if(!account||account.role!=="administrator")redirect("/account");
 const {id}=await params;if(!/^[0-9a-f-]{36}$/i.test(id))notFound();
 const client=await createClient(true);const {data,error}=await client.rpc("author_eligibility_workspace",{p_author:id});
 if(error?.code==="42501")notFound();if(error||!data)throw new Error("Unable to load application");
 const a=data as Application;
 return <main className="account-frame space-y-4"><Link href="/account/author-applications" className="text-sm underline">Back to applications</Link><h1 className="text-xl font-semibold break-words">{a.display_name}</h1>
 <section className="management-card space-y-4"><div className="flex flex-wrap justify-between gap-2"><h2 className="font-semibold">Eligibility</h2><p className="font-medium">{labels[a.state]}</p></div>
 {!a.active&&<p className="text-sm">Account restricted.</p>}
 {a.evidence&&<div><h3 className="field-label">Submitted evidence</h3><p className="whitespace-pre-wrap break-words text-sm">{a.evidence}</p></div>}
 {a.active&&a.state==="submitted"&&<EligibilityForm key={"start-"+a.revision} application={a} operation={randomUUID()} mode="start"/>}
 {a.active&&reviewable(a.state)&&<div className="border-t pt-4"><EligibilityForm key={"review-"+a.revision} application={a} operation={randomUUID()} mode="review"/></div>}
 {a.active&&a.state==="approved"&&<details className="border-t pt-3"><summary className="text-sm cursor-pointer">Restrict eligibility</summary><div className="mt-3"><EligibilityForm key={"restrict-"+a.revision} application={a} operation={randomUUID()} mode="restrict"/></div></details>}
 </section><ApplicationHistory application={a}/></main>;
}
