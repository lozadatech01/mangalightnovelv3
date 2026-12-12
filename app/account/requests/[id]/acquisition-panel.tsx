"use client";
import Link from "next/link";
import {useActionState} from "react";
import {prepareAcquisition,bindAcquisition,releaseAcquisition} from "@/app/actions/acquisition";
type State={notice?:string;error?:string};
type Workspace={state:string;intent?:{id:string;amount_minor:number;medium:string;quote_revision:number;quote_valid_until:string;evidence_hash:string;grant_expires_at?:string|null;no_grant_reason?:string|null;created_at:string};commitment?:{id:string;state:string;created_at:string;quote:unknown}|null;history?:{action:string;from_state:string|null;to_state:string;source:string;recorded_at:string;details:Record<string,unknown>}[]};
const money=(n:number)=>new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(n/100);
const date=(s:string)=>new Date(s).toLocaleString("en-PH",{timeZone:"Asia/Manila"});
export function AcquisitionPanel({inquiry,role,negotiationState,expired,workspace}:{inquiry:string;role:string;negotiationState:string;expired:boolean;workspace:Workspace}){
 const [prepareState,prepare,pendingPrepare]=useActionState(prepareAcquisition,{} as State);
 const [bindState,bind,pendingBind]=useActionState(bindAcquisition,{} as State);
 const [releaseState,release,pendingRelease]=useActionState(releaseAcquisition,{} as State);
 const admin=role==="administrator",intent=workspace.intent;
 return <section className="management-card space-y-3">
  <h2 className="font-semibold">Headquarters acquisition authority</h2>
  <p className="text-sm text-neutral-600">A mutually agreed quotation remains nonbinding until Headquarters authorizes its exact scope and the Department Administrator binds the resulting commitment.</p>
  {workspace.state==="not_prepared"&&<><p className="text-sm">{admin?"No HQ request has been prepared for this quotation.":"The agreed quotation is awaiting Department Administrator review."}</p>{admin&&negotiationState==="agreed"&&!expired&&<form action={prepare}><input type="hidden" name="inquiry" value={inquiry}/><button className="primary-button" disabled={pendingPrepare}>{pendingPrepare?"Preparing…":"Request HQ authorization"}</button></form>}</>}
  {intent&&<div className="space-y-2 border-t pt-3">
   <p className="font-medium">{workspace.state==="prepared"?"Awaiting Headquarters":workspace.state==="granted"?"HQ authorization granted":workspace.state==="declined"?"HQ declined without grant":workspace.state==="bound"?"Commitment bound":workspace.state==="released"?"Authorization released":workspace.state}</p>
   <p className="text-sm">Agreed quotation revision {intent.quote_revision} · {money(intent.amount_minor)} · {intent.medium==="digital"?"Digital license":"Finished physical books"}</p>
   <p className="text-xs break-all">Intent {intent.id} · Evidence {intent.evidence_hash}</p>
   <p className="text-sm">Quotation valid until {date(intent.quote_valid_until)}</p>
   {intent.grant_expires_at&&<p className="text-sm">HQ authorization expires {date(intent.grant_expires_at)}</p>}
   {intent.no_grant_reason&&<p className="text-sm whitespace-pre-wrap">Reason: {intent.no_grant_reason}</p>}
   {workspace.state==="prepared"&&<p className="text-sm">The signed request is queued. <Link className="underline" href="/account/connections">Process pending system transfers</Link> and wait for the HQ decision.</p>}
   {admin&&workspace.state==="granted"&&<form action={bind} className="space-y-2"><input type="hidden" name="inquiry" value={inquiry}/><input type="hidden" name="intent" value={intent.id}/><p className="text-sm">Bind only if the accepted quotation is still current and the exact grant remains valid.</p><button className="primary-button" disabled={pendingBind}>{pendingBind?"Binding…":"Bind HQ-authorized commitment"}</button></form>}
   {admin&&workspace.state==="granted"&&<form action={release} className="space-y-2 border-t pt-2"><input type="hidden" name="inquiry" value={inquiry}/><input type="hidden" name="intent" value={intent.id}/><label className="block text-sm">Reason to release unused authority<textarea name="reason" required maxLength={2000} className="field mt-1"/></label><button className="secondary-button" disabled={pendingRelease}>{pendingRelease?"Releasing…":"Release unused authorization"}</button></form>}
  </div>}
  {workspace.commitment&&<div className="border-t pt-3 space-y-1"><p className="font-medium">Binding commitment</p><p className="text-sm">State: {workspace.commitment.state}</p><p className="text-xs break-all">Commitment {workspace.commitment.id}</p><p className="text-sm">Created {date(workspace.commitment.created_at)}</p><p className="text-sm">Publisher delivery and acceptance are the next required steps. No public publication or Reader sale is implied by binding.</p></div>}
  {workspace.history?.length? <details className="border-t pt-3"><summary className="cursor-pointer text-sm font-medium">Authority history</summary><div className="space-y-2 mt-2">{workspace.history.map((h,i)=><div key={i} className="text-sm border-b pb-2"><p>{h.source} · {h.action.replaceAll("_"," ")}</p><p className="text-xs text-neutral-600">{date(h.recorded_at)}</p></div>)}</div></details>:null}
  {[prepareState,bindState,releaseState].map((s,i)=>s.notice?<p key={i} role="status" className="text-sm">{s.notice}</p>:s.error?<p key={i} role="alert" className="text-sm text-red-700">{s.error}</p>:null)}
 </section>;
}
