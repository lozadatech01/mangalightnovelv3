export type Chapter={id:string;label:string;assets:string[]};
export type Manifest={title:string;format:"manga"|"light_novel";creator:string;synopsis:string;rights:string;cover:string;chapters:Chapter[]};
export type Asset={id:string;filename:string;mime:string;path:string;ready:boolean};
export type Work={id:string;author:string;state:string;revision:number;manifest:Manifest;eligible:boolean|null;assets:Asset[];history:{revision:number;state:string;note:string;target:string;recorded_at:string}[]};
export type Summary={id:string;author:string;state:string;revision:number;title:string};
export const labels:Record<string,string>={draft:"Draft",submitted:"Submitted",under_review:"Under review",correction_requested:"Correction requested",suitable:"Suitable for acquisition",rejected:"Rejected",withdrawn:"Withdrawn"};
