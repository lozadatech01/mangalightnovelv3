import Link from "next/link";
import {redirect,notFound} from "next/navigation";
import {getCurrentAccount} from "@/lib/auth/account";
import {createClient} from "@/lib/supabase/server";
import type {Work} from "@/lib/works/types";
import {WorkEditor} from "./work-editor";
export const dynamic="force-dynamic";
export default async function WorkPage({params}:{params:Promise<{id:string}>}){
 const account=await getCurrentAccount();if(!account||!["author","administrator"].includes(account.role))redirect("/account");
 const {id}=await params;if(!/^[0-9a-f-]{36}$/i.test(id))notFound();
 const client=await createClient(true);const {data,error}=await client.rpc("ml_work_workspace",{p_work:id});if(error?.code==="42501")notFound();if(error||!data)throw new Error("Unable to load work");
 return <main className="account-frame space-y-4"><Link className="text-sm underline" href="/account/works">Back to {account.role==="author"?"My Works":"submissions"}</Link><WorkEditor key={id+":"+data.revision} work={data as Work} author={account.role==="author"}/></main>;
}
