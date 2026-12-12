import Link from "next/link";
import {redirect} from "next/navigation";
import {randomUUID} from "node:crypto";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import {editable,labels,type Application} from "@/lib/eligibility/types";
import {ApplicationHistory,EligibilityForm} from "../eligibility-components";
export const dynamic="force-dynamic";
export default async function EligibilityPage(){
 const account=await getCurrentAccount();if(!account||account.role!=="author")redirect("/account");
 const client=await createClient(true);const {data,error}=await client.rpc("author_eligibility_workspace");
 if(error||!data)throw new Error("Unable to load your application");
 const a=data as Application;
 const latest=a.history.find(h=>h.note);
 return <main className="account-frame space-y-4"><Link href="/account" className="text-sm underline">Back to account</Link><h1 className="text-xl font-semibold">Author application</h1>
 <section className="management-card space-y-4"><div className="flex flex-wrap justify-between gap-2"><h2 className="font-semibold">Eligibility</h2><p className="font-medium">{labels[a.state]}</p></div>
 {latest&&<p className="text-sm whitespace-pre-wrap break-words">{latest.note}</p>}
 {editable(a.state)?<EligibilityForm key={"apply-"+a.revision} application={a} operation={randomUUID()} mode="application"/>:a.evidence&&<div><h3 className="field-label">Submitted evidence</h3><p className="whitespace-pre-wrap break-words text-sm">{a.evidence}</p></div>}
 {["draft","submitted","under_review","correction_requested"].includes(a.state)&&<details className="border-t pt-3"><summary className="text-sm cursor-pointer">Withdraw application</summary><div className="mt-3"><EligibilityForm key={"withdraw-"+a.revision} application={a} operation={randomUUID()} mode="withdraw"/></div></details>}
 </section><ApplicationHistory application={a}/></main>;
}
