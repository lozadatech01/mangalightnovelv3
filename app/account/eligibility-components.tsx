"use client";
import {useActionState,useState} from "react";
import {changeEligibility} from "@/app/actions/eligibility";
import {labels,type Application,type FormState} from "@/lib/eligibility/types";
type Mode="application"|"withdraw"|"review"|"start"|"restrict";
export function EligibilityForm({application,operation,mode}:{application:Application;operation:string;mode:Mode}){
 const [state,action,pending]=useActionState(changeEligibility,{} as FormState);
 const [evidence,setEvidence]=useState(application.evidence);
 const [note,setNote]=useState("");
 const [decision,setDecision]=useState("");
 const id=mode+"-"+application.author_id;
 return <form action={action} className="space-y-3" aria-busy={pending}>
  <input type="hidden" name="author" value={application.author_id}/><input type="hidden" name="revision" value={application.revision}/><input type="hidden" name="operation" value={operation}/>
  {mode==="application"?<>
    <label className="field-label" htmlFor={id}>Eligibility evidence</label>
    <textarea id={id} name="evidence" className="field" rows={6} maxLength={8000} value={evidence} onChange={e=>setEvidence(e.target.value)} placeholder="Describe your eligibility and identify the supporting evidence."/>
    <div className="flex flex-wrap gap-2"><button className="secondary-button" name="action" value="draft" disabled={pending}>Save draft</button><button className="primary-button" name="action" value="submit" disabled={pending||!evidence.trim()}>Submit application</button></div>
  </>:mode==="start"?<button className="secondary-button" name="action" value="start_review" disabled={pending}>Start review</button>:<>
    {mode==="review"?<><label className="field-label" htmlFor={id+"-decision"}>Decision</label><select className="field" id={id+"-decision"} name="action" required value={decision} onChange={e=>setDecision(e.target.value)}><option value="" disabled>Select decision</option><option value="request_correction">Request correction</option><option value="approve">Approve eligibility</option><option value="reject">Reject application</option></select></>:<input type="hidden" name="action" value={mode==="withdraw"?"withdraw":"restrict"}/>}
    <label className="field-label" htmlFor={id}>Reason{mode==="review"?" / review findings":""}</label>
    <textarea className="field" id={id} name="note" rows={3} required maxLength={4000} value={note} onChange={e=>setNote(e.target.value)}/>
    <button className={mode==="review"?"primary-button":"secondary-button"} disabled={pending||!note.trim()||(mode==="review"&&!decision)}>{mode==="review"?"Record decision":mode==="withdraw"?"Withdraw application":"Restrict eligibility"}</button>
  </>}
  {pending&&<p className="text-sm" role="status">Saving…</p>}{state.error&&<p className="text-sm text-red-700" role="alert">{state.error}</p>}{state.notice&&<p className="text-sm" role="status">{state.notice}</p>}
 </form>;
}
export function ApplicationHistory({application}:{application:Application}){
 if(!application.history.length)return null;
 return <details className="management-card"><summary className="font-semibold cursor-pointer">Application history</summary><ol className="mt-3 space-y-3">{application.history.map(h=><li key={h.revision} className="border-b pb-3 last:border-b-0"><p className="font-medium">{labels[h.state]}</p><p className="text-xs text-neutral-600">{new Intl.DateTimeFormat("en-PH",{dateStyle:"medium",timeStyle:"short",timeZone:"Asia/Manila"}).format(new Date(h.recorded_at))}</p>{h.note&&<p className="mt-1 whitespace-pre-wrap break-words text-sm">{h.note}</p>}</li>)}</ol></details>;
}
