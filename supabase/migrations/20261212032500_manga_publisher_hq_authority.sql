-- FR-ML01/04, CMD09, I02: bind an agreed Publisher quote only after exact HQ authority.
create table loxada_acquisition.authority_intent(id uuid primary key default gen_random_uuid(),inquiry_id uuid not null references loxada_acquisition.inquiry(id),quote_revision integer not null check(quote_revision>0),source_intent uuid not null unique,version integer not null default 1 check(version=1),publisher_id uuid not null references loxada_manga.account(id),medium text not null check(medium in ('digital','physical')),amount_minor bigint not null check(amount_minor>0),quote_valid_until timestamptz not null,evidence_hash text not null check(evidence_hash~'^[0-9a-f]{64}$'),payload jsonb not null check(jsonb_typeof(payload)='object'),state text not null default 'prepared' check(state in ('prepared','granted','declined','bound','released')),grant_payload jsonb,no_grant_payload jsonb,created_by uuid not null references loxada_manga.account(id),operation_key uuid not null,created_at timestamptz not null default clock_timestamp(),updated_at timestamptz not null default clock_timestamp(),unique(inquiry_id,quote_revision),unique(created_by,operation_key));
create table loxada_acquisition.commitment(id uuid primary key,authority_intent_id uuid not null unique references loxada_acquisition.authority_intent(id),inquiry_id uuid not null references loxada_acquisition.inquiry(id),publisher_id uuid not null references loxada_manga.account(id),medium text not null check(medium in ('digital','physical')),quote_revision integer not null,quote_snapshot jsonb not null,scope_payload jsonb not null,state text not null default 'active' check(state in ('active','completed','terminated')),created_by uuid not null references loxada_manga.account(id),operation_key uuid not null unique,created_at timestamptz not null default clock_timestamp());
create table loxada_acquisition.authority_event(id bigint generated always as identity primary key,intent_id uuid not null references loxada_acquisition.authority_intent(id),actor_id uuid references loxada_manga.account(id),source text not null check(source in ('administrator','headquarters','system')),action text not null check(action in ('prepared','grant_received','no_grant_received','bound','released')),from_state text,to_state text not null,operation_key uuid,details jsonb not null default '{}'::jsonb,recorded_at timestamptz not null default clock_timestamp());
create unique index manga_authority_event_operation on loxada_acquisition.authority_event(actor_id,operation_key) where actor_id is not null and operation_key is not null;
alter table loxada_acquisition.authority_intent enable row level security;alter table loxada_acquisition.commitment enable row level security;alter table loxada_acquisition.authority_event enable row level security;
revoke all on loxada_acquisition.authority_intent,loxada_acquisition.commitment,loxada_acquisition.authority_event from public,anon,authenticated,service_role;
create function loxada_acquisition.receive_grant(p jsonb) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare i loxada_acquisition.authority_intent%rowtype;expiry timestamptz;hold uuid;
begin
 if jsonb_typeof(p) is distinct from 'object' or (select count(*) from jsonb_object_keys(p))<>7 or not(p ?& array['hold_id','intent_id','version','amount_minor','currency','evidence_hash','expires_at']) then raise exception 'Invalid Manga grant';end if;
 hold:=(p->>'hold_id')::uuid;select * into strict i from loxada_acquisition.authority_intent where source_intent=(p->>'intent_id')::uuid for update;expiry:=(p->>'expires_at')::timestamptz;
 if (p->>'version')::integer<>i.version or p->>'amount_minor'<>i.amount_minor::text or p->>'currency'<>'PHP' or p->>'evidence_hash'<>i.evidence_hash or expiry is null or expiry>i.quote_valid_until or expiry<=clock_timestamp() then raise exception 'Manga grant scope mismatch';end if;
 if i.grant_payload is not null then if i.grant_payload is distinct from p then raise exception 'Manga grant replay conflict';end if;return jsonb_build_object('status','accepted','hold_id',hold);end if;
 if i.state<>'prepared' then raise exception 'Manga intent no longer eligible';end if;
 update loxada_acquisition.authority_intent set state='granted',grant_payload=p,updated_at=clock_timestamp() where id=i.id;
 insert into loxada_acquisition.authority_event(intent_id,source,action,from_state,to_state,details) values(i.id,'headquarters','grant_received','prepared','granted',p);
 return jsonb_build_object('status','accepted','hold_id',hold);
end $$;
create function loxada_acquisition.receive_no_grant(p jsonb) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare i loxada_acquisition.authority_intent%rowtype;decided timestamptz;
begin
 if jsonb_typeof(p) is distinct from 'object' or (select count(*) from jsonb_object_keys(p))<>6 or not(p ?& array['intent_id','version','evidence_hash','decision','reason','decided_at']) then raise exception 'Invalid Manga no-grant';end if;
 select * into strict i from loxada_acquisition.authority_intent where source_intent=(p->>'intent_id')::uuid for update;decided:=(p->>'decided_at')::timestamptz;
 if (p->>'version')::integer<>i.version or p->>'evidence_hash'<>i.evidence_hash or p->>'decision'<>'declined' or coalesce(length(btrim(p->>'reason')),0) not between 1 and 4000 or decided is null or decided>clock_timestamp() then raise exception 'Manga no-grant scope mismatch';end if;
 if i.no_grant_payload is not null then if i.no_grant_payload is distinct from p then raise exception 'Manga no-grant replay conflict';end if;return jsonb_build_object('status','accepted','intent_id',i.source_intent,'decision','declined');end if;
 if i.state<>'prepared' then raise exception 'Manga intent already resolved';end if;
 update loxada_acquisition.authority_intent set state='declined',no_grant_payload=p,updated_at=clock_timestamp() where id=i.id;
 insert into loxada_acquisition.authority_event(intent_id,source,action,from_state,to_state,details) values(i.id,'headquarters','no_grant_received','prepared','declined',p);
 return jsonb_build_object('status','accepted','intent_id',i.source_intent,'decision','declined');
end $$;
create function loxada_acquisition.prepare(p_inquiry uuid,p_operation uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account;x loxada_acquisition.inquiry%rowtype;e loxada_acquisition.event%rowtype;q loxada_acquisition.event%rowtype;old loxada_acquisition.authority_intent%rowtype;source uuid;total bigint;lines jsonb;advances jsonb;payload jsonb;hash_value text;intent_id uuid;
begin
 a:=loxada_submission.actor();if a.id is null or a.role<>'administrator' or p_operation is null then raise exception 'Not authorized' using errcode='42501';end if;
 perform 1 from loxada_manga.account where id=a.id and active for share;if not found or loxada_enrollment.subject() is null then raise exception 'Not authorized' using errcode='42501';end if;
 select * into strict x from loxada_acquisition.inquiry where id=p_inquiry for update;select * into e from loxada_acquisition.event where inquiry_id=x.id order by revision desc limit 1;
 if e.state<>'agreed' or e.quote_revision is null then raise exception 'Mutually agreed quotation required';end if;
 select * into strict q from loxada_acquisition.event where inquiry_id=x.id and revision=e.quote_revision and action='offer' and actor_id=x.publisher_id;
 if (q.quote->>'valid_until')::timestamptz<=clock_timestamp() then raise exception 'Quotation expired';end if;
 select * into old from loxada_acquisition.authority_intent where inquiry_id=x.id and quote_revision=q.revision;
 if found then if old.created_by<>a.id then raise exception 'Acquisition already prepared';end if;return jsonb_build_object('intent_id',old.source_intent,'state',old.state,'amount_minor',old.amount_minor,'evidence_hash',old.evidence_hash);end if;
 if exists(select 1 from loxada_acquisition.authority_intent where created_by=a.id and operation_key=p_operation) then raise exception 'Operation key already used';end if;
 total:=loxada_acquisition.quote_total(q.quote,x.medium);source:=gen_random_uuid();
 select jsonb_agg(jsonb_build_object('publication_id',gen_random_uuid(),'title',line_item->>'title','format',line_item->>'format','edition',line_item->>'edition','language',line_item->>'language','scope',line_item->>'scope','quantity',line_item->>'quantity','method',line_item->>'method','amount_minor',line_item->>'amount_minor','advance_minor',line_item->>'advance_minor','holder',line_item->>'holder','evidence',line_item->>'evidence','delivery',line_item->>'delivery','due_trigger',line_item->>'due_trigger')||case when x.medium='digital' then jsonb_build_object('rights',jsonb_build_object('territory','PH','rights_start',line_item->>'rights_start','rights_end',line_item->>'rights_end','promotion',line_item->'promotion','restrictions',line_item->>'restrictions')) else '{}'::jsonb end order by ord) into lines from jsonb_array_elements(q.quote->'lines') with ordinality as z(line_item,ord);
 select jsonb_agg(to_jsonb(line_item->>'advance_minor') order by ord) into advances from jsonb_array_elements(q.quote->'lines') with ordinality as z(line_item,ord);
 payload:=jsonb_build_object('intent_id',source,'version',1,'source_kind','publisher_quote','source_inquiry_id',x.id,'quote_revision',q.revision,'supplier_id',x.publisher_id,'supplier_role','publisher','medium',x.medium,'amount_minor',total::text,'currency','PHP','quote_valid_until',q.quote->>'valid_until','terms',q.quote->>'terms','lines',lines,'payment_schedule',jsonb_build_object('trigger','line_specific','advance_by_line',advances));
 hash_value:=encode(sha256(convert_to(payload::text,'UTF8')),'hex');payload:=payload||jsonb_build_object('evidence_hash',hash_value);
 insert into loxada_acquisition.authority_intent(inquiry_id,quote_revision,source_intent,publisher_id,medium,amount_minor,quote_valid_until,evidence_hash,payload,created_by,operation_key) values(x.id,q.revision,source,x.publisher_id,x.medium,total,(q.quote->>'valid_until')::timestamptz,hash_value,payload,a.id,p_operation) returning id into intent_id;
 insert into loxada_acquisition.authority_event(intent_id,actor_id,source,action,from_state,to_state,operation_key,details) values(intent_id,a.id,'administrator','prepared','agreed','prepared',p_operation,jsonb_build_object('inquiry_id',x.id,'quote_revision',q.revision));
 perform loxada_link.enqueue('hq-v3-classroom','manga.authority.intent',source::text,payload);
 return jsonb_build_object('intent_id',source,'state','prepared','amount_minor',total,'evidence_hash',hash_value);
end $$;
create function loxada_acquisition.bind(p_intent uuid,p_operation uuid) returns uuid language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account;i loxada_acquisition.authority_intent%rowtype;x loxada_acquisition.inquiry%rowtype;e loxada_acquisition.event%rowtype;q loxada_acquisition.event%rowtype;c loxada_acquisition.commitment%rowtype;result uuid;g jsonb;hold uuid;
begin
 a:=loxada_submission.actor();if a.id is null or a.role<>'administrator' or p_operation is null then raise exception 'Not authorized' using errcode='42501';end if;perform 1 from loxada_manga.account where id=a.id and active for share;if not found or loxada_enrollment.subject() is null then raise exception 'Not authorized' using errcode='42501';end if;
 select * into strict i from loxada_acquisition.authority_intent where source_intent=p_intent for update;select * into c from loxada_acquisition.commitment where authority_intent_id=i.id;
 if found then if c.operation_key<>p_operation then raise exception 'Commitment already bound';end if;return c.id;end if;
 if exists(select 1 from loxada_acquisition.commitment where operation_key=p_operation) then raise exception 'Operation key already used';end if;
 if i.state<>'granted' or i.grant_payload is null then raise exception 'HQ grant required';end if;g:=i.grant_payload;hold:=(g->>'hold_id')::uuid;if (g->>'expires_at')::timestamptz<=clock_timestamp() then raise exception 'HQ grant expired';end if;
 select * into strict x from loxada_acquisition.inquiry where id=i.inquiry_id;select * into e from loxada_acquisition.event where inquiry_id=x.id order by revision desc limit 1;
 if e.state<>'agreed' or e.quote_revision<>i.quote_revision then raise exception 'Agreed quotation changed';end if;
 select * into strict q from loxada_acquisition.event where inquiry_id=x.id and revision=i.quote_revision and action='offer';
 if (q.quote->>'valid_until')::timestamptz<=clock_timestamp() or q.actor_id<>i.publisher_id or loxada_acquisition.quote_total(q.quote,x.medium)<>i.amount_minor then raise exception 'Agreed quotation no longer eligible';end if;
 result:=gen_random_uuid();insert into loxada_acquisition.commitment(id,authority_intent_id,inquiry_id,publisher_id,medium,quote_revision,quote_snapshot,scope_payload,created_by,operation_key) values(result,i.id,x.id,x.publisher_id,x.medium,i.quote_revision,q.quote,i.payload,a.id,p_operation);
 update loxada_acquisition.authority_intent set state='bound',updated_at=clock_timestamp() where id=i.id;
 insert into loxada_acquisition.authority_event(intent_id,actor_id,source,action,from_state,to_state,operation_key,details) values(i.id,a.id,'administrator','bound','granted','bound',p_operation,jsonb_build_object('commitment_id',result,'hold_id',hold));
 perform loxada_link.enqueue('hq-v3-classroom','manga.authority.terminal',i.source_intent::text,jsonb_build_object('hold_id',hold,'intent_id',i.source_intent,'version',i.version,'evidence_hash',i.evidence_hash,'terminal_key',i.source_intent::text,'disposition','bound','commitment_id',result,'terminal_at',clock_timestamp()));return result;
end $$;
create function loxada_acquisition.release(p_intent uuid,p_operation uuid,p_reason text) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account;i loxada_acquisition.authority_intent%rowtype;hold uuid;reason text:=btrim(coalesce(p_reason,''));
begin
 a:=loxada_submission.actor();if a.id is null or a.role<>'administrator' or p_operation is null or length(reason) not between 1 and 2000 then raise exception 'Not authorized or reason missing' using errcode='42501';end if;perform 1 from loxada_manga.account where id=a.id and active for share;if not found or loxada_enrollment.subject() is null then raise exception 'Not authorized' using errcode='42501';end if;
 select * into strict i from loxada_acquisition.authority_intent where source_intent=p_intent for update;if i.state='released' then return jsonb_build_object('state','released');end if;
 if i.state<>'granted' or i.grant_payload is null or exists(select 1 from loxada_acquisition.commitment where authority_intent_id=i.id) then raise exception 'Only an unbound grant can be released';end if;
 hold:=(i.grant_payload->>'hold_id')::uuid;update loxada_acquisition.authority_intent set state='released',updated_at=clock_timestamp() where id=i.id;
 insert into loxada_acquisition.authority_event(intent_id,actor_id,source,action,from_state,to_state,operation_key,details) values(i.id,a.id,'administrator','released','granted','released',p_operation,jsonb_build_object('reason',reason,'hold_id',hold));
 perform loxada_link.enqueue('hq-v3-classroom','manga.authority.terminal',i.source_intent::text,jsonb_build_object('hold_id',hold,'intent_id',i.source_intent,'version',i.version,'evidence_hash',i.evidence_hash,'terminal_key',i.source_intent::text,'disposition','never_bound','commitment_id',null,'terminal_at',clock_timestamp()));return jsonb_build_object('state','released');
end $$;
create function loxada_acquisition.acquisition_workspace(p_inquiry uuid) returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_manga.account;x loxada_acquisition.inquiry%rowtype;i loxada_acquisition.authority_intent;c loxada_acquisition.commitment;
begin
 a:=loxada_submission.actor();if a.id is null or a.role not in ('administrator','publisher') then raise exception 'Not authorized' using errcode='42501';end if;select * into strict x from loxada_acquisition.inquiry where id=p_inquiry;if a.role='publisher' and x.publisher_id<>a.id then raise exception 'Not authorized' using errcode='42501';end if;
 select * into i from loxada_acquisition.authority_intent where inquiry_id=x.id order by created_at desc limit 1;if i.id is null then return jsonb_build_object('inquiry_id',x.id,'state','not_prepared');end if;select * into c from loxada_acquisition.commitment where authority_intent_id=i.id;
 return jsonb_build_object('inquiry_id',x.id,'state',i.state,'intent',jsonb_build_object('id',i.source_intent,'amount_minor',i.amount_minor,'medium',i.medium,'quote_revision',i.quote_revision,'quote_valid_until',i.quote_valid_until,'evidence_hash',i.evidence_hash,'grant_expires_at',i.grant_payload->>'expires_at','no_grant_reason',i.no_grant_payload->>'reason','created_at',i.created_at),'commitment',case when c.id is null then null else jsonb_build_object('id',c.id,'state',c.state,'created_at',c.created_at,'quote',c.quote_snapshot) end,'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.recorded_at desc) from(select action,from_state,to_state,source,details,recorded_at from loxada_acquisition.authority_event where intent_id=i.id order by recorded_at desc limit 50)h),'[]'::jsonb));
end $$;
create or replace function loxada_link.dispatch(p_peer text,p_operation text,p_payload jsonb) returns jsonb language plpgsql set search_path=pg_catalog as $$
begin
 if p_operation='ping' and p_payload='{}'::jsonb then return jsonb_build_object('status','accepted','peer',loxada_link.identity());end if;
 if p_peer='hq-v3-classroom' then case p_operation when 'manga.authority.grant' then return loxada_acquisition.receive_grant(p_payload);when 'manga.authority.no_grant' then return loxada_acquisition.receive_no_grant(p_payload);else null;end case;end if;
 raise exception 'operation unavailable' using errcode='22023';
end $$;
create or replace function loxada_link.on_result(p_job loxada_link.job,p_result jsonb) returns void language plpgsql set search_path=pg_catalog as $$
begin
 if p_job.operation='ping' and p_result->>'status'='accepted' and p_result->>'peer' is distinct from p_job.peer then raise exception 'peer response mismatch';end if;
 if p_job.peer='hq-v3-classroom' and p_job.operation='manga.authority.intent' and p_result->>'status'='accepted' and p_result->>'intent_id' is distinct from p_job.payload->>'intent_id' then raise exception 'Manga intent acknowledgement mismatch';end if;
 if p_job.peer='hq-v3-classroom' and p_job.operation='manga.authority.terminal' and p_result->>'status'='accepted' and (p_result->>'hold_id',p_result->>'disposition') is distinct from (p_job.payload->>'hold_id',p_job.payload->>'disposition') then raise exception 'Manga terminal acknowledgement mismatch';end if;
end $$;
create function public.ml_acquisition_prepare(p_inquiry uuid,p_operation uuid) returns jsonb language sql security invoker set search_path=pg_catalog as $$select loxada_acquisition.prepare(p_inquiry,p_operation)$$;
create function public.ml_acquisition_bind(p_intent uuid,p_operation uuid) returns uuid language sql security invoker set search_path=pg_catalog as $$select loxada_acquisition.bind(p_intent,p_operation)$$;
create function public.ml_acquisition_release(p_intent uuid,p_operation uuid,p_reason text) returns jsonb language sql security invoker set search_path=pg_catalog as $$select loxada_acquisition.release(p_intent,p_operation,p_reason)$$;
create function public.ml_acquisition_workspace(p_inquiry uuid) returns jsonb language sql stable security invoker set search_path=pg_catalog as $$select loxada_acquisition.acquisition_workspace(p_inquiry)$$;
revoke all on function loxada_acquisition.receive_grant(jsonb),loxada_acquisition.receive_no_grant(jsonb) from public,anon,authenticated,service_role;
revoke all on function loxada_acquisition.prepare(uuid,uuid),loxada_acquisition.bind(uuid,uuid),loxada_acquisition.release(uuid,uuid,text),loxada_acquisition.acquisition_workspace(uuid),public.ml_acquisition_prepare(uuid,uuid),public.ml_acquisition_bind(uuid,uuid),public.ml_acquisition_release(uuid,uuid,text),public.ml_acquisition_workspace(uuid) from public,anon,authenticated,service_role;
grant execute on function loxada_acquisition.prepare(uuid,uuid),loxada_acquisition.bind(uuid,uuid),loxada_acquisition.release(uuid,uuid,text),loxada_acquisition.acquisition_workspace(uuid),public.ml_acquisition_prepare(uuid,uuid),public.ml_acquisition_bind(uuid,uuid),public.ml_acquisition_release(uuid,uuid,text),public.ml_acquisition_workspace(uuid) to authenticated;
update loxada_link.peer_key set capabilities=array['ping','manga.authority.intent','manga.authority.terminal'] where peer='hq-v3-classroom' and direction='send' and enabled;
update loxada_link.peer_key set capabilities=array['ping','manga.authority.grant','manga.authority.no_grant'] where peer='hq-v3-classroom' and direction='receive' and enabled;
notify pgrst,'reload schema';
