export type Medium="digital"|"physical";
export type Line={id:string;title:string;format:"manga"|"light_novel";edition:string;language:string;scope:string;quantity:number;method:"fixed"|"per_accepted_unit";amount_minor:number;advance_minor:number;holder:string;evidence:string;rights_start?:string;rights_end?:string;promotion?:boolean;restrictions:string;delivery:string;due_trigger:string};
export type Quote={currency:"PHP";valid_until:string;lines:Line[];terms:string};
export type Summary={id:string;subject:string;medium:Medium;publisher:string;state:string;revision:number};
export type Workspace={actor:string;rows:Summary[];publishers:{id:string;display_name:string}[]};
export type Inquiry=Summary&{scope:string;actor:string;role:string;quote:Quote|null;quote_revision:number|null;quote_actor:string|null;quote_role:string|null;expired:boolean;total_minor:number|null;history:{revision:number;action:string;state:string;quote_revision:number|null;quote:Quote|null;note:string;recorded_at:string;actor:string}[]};
export const labels:Record<string,string>={open:"Open",offered:"Quotation offered",agreed:"Terms agreed · pending authorization",declined:"Declined",withdrawn:"Withdrawn",closed:"Closed"};
export const money=(minor:number)=>new Intl.NumberFormat("en-PH",{style:"currency",currency:"PHP"}).format(minor/100);
export const mediumLabel=(m:Medium)=>m==="digital"?"Digital licensing":"Finished books";
