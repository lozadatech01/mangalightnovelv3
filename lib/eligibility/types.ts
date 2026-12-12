export type EligibilityState = "none"|"draft"|"submitted"|"under_review"|"correction_requested"|"approved"|"rejected"|"withdrawn"|"restricted";
export const labels: Record<EligibilityState,string> = {none:"Not applied",draft:"Draft",submitted:"Submitted",under_review:"Under review",correction_requested:"Correction requested",approved:"Approved",rejected:"Rejected",withdrawn:"Withdrawn",restricted:"Restricted"};
export type ApplicationSummary={author_id:string;display_name:string;active:boolean;state:EligibilityState;revision:number;recorded_at:string};
export type Application=ApplicationSummary&{evidence:string;eligible:boolean;history:{revision:number;action:string;state:EligibilityState;note:string;evidence_revision:number;recorded_at:string}[]};
export type FormState={error?:string;notice?:string};
export const editable=(state:EligibilityState)=>["none","draft","correction_requested","withdrawn","rejected","restricted"].includes(state);
export const reviewable=(state:EligibilityState)=>["submitted","under_review"].includes(state);
