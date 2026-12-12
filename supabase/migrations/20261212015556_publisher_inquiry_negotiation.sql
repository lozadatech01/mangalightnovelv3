-- FR-12 / FR-ML04 / CMD09: nonbinding publisher negotiations only.
create schema loxada_acquisition;
revoke all on schema loxada_acquisition from public,anon,authenticated,service_role;
grant usage on schema loxada_acquisition to authenticated;
create table loxada_acquisition.inquiry(
 id uuid primary key,publisher_id uuid not null references loxada_manga.account(id),
 opened_by uuid not null references loxada_manga.account(id),medium text not null check(medium in ('digital','physical')),
 subject text not null check(length(subject) between 1 and 200), initial_scope text not null check(length(initial_scope) between 1 and 4000),
 created_at timestamptz not null default clock_timestamp()
);
create index on loxada_acquisition.inquiry(publisher_id,id);
create table loxada_acquisition.event(
 inquiry_id uuid not null references loxada_acquisition.inquiry(id), revision integer not null check(revision>0),
 actor_id uuid not null references loxada_manga.account(id),operation uuid not null,expected integer not null check(expected>=0),
 action text not null check(action in ('message','offer','agree','decline','withdraw','close')),
 state text not null check(state in ('open','offered','agreed','declined','withdrawn','closed')),
 quote_revision integer,quote jsonb,note text not null check(length(note)<=4000),recorded_at timestamptz not null default clock_timestamp(),
 primary key(inquiry_id,revision),unique(actor_id,operation),
 foreign key(inquiry_id,quote_revision) references loxada_acquisition.event(inquiry_id,revision),
 check((action='offer')=(quote is not null)),check(quote_revision is null or quote_revision<=revision)
);
alter table loxada_acquisition.inquiry enable row level security;
alter table loxada_acquisition.event enable row level security;
revoke all on all tables in schema loxada_acquisition from public,anon,authenticated,service_role;
create function loxada_acquisition.quote_total(p_quote jsonb,p_medium text) returns bigint
language plpgsql immutable set search_path=pg_catalog as $$
declare l jsonb; ids uuid[]:='{}'; i uuid; q bigint; amount bigint; total bigint:=0; method text; start_date date; end_date date;
begin
 if p_quote is null or jsonb_typeof(p_quote)<>'object' or pg_column_size(p_quote)>200000 or (p_quote-array['currency','valid_until','lines','terms'])<>'{}'::jsonb or p_quote->>'currency' is distinct from 'PHP'
 or jsonb_typeof(p_quote->'lines') is distinct from 'array' or coalesce(length(trim(p_quote->>'terms')),0) not between 1 and 8000 or jsonb_array_length(p_quote->'lines') not between 1 and 100
 or coalesce(p_quote->>'valid_until','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(Z|[+-][0-9]{2}:[0-9]{2})$' then raise exception 'Invalid quotation' using errcode='22023';end if;
 perform (p_quote->>'valid_until')::timestamptz;
 for l in select * from jsonb_array_elements(p_quote->'lines') loop
 if jsonb_typeof(l)<>'object' or (l-array['id','title','format','edition','language','scope','quantity','method','amount_minor','holder','evidence','rights_start','rights_end','promotion','restrictions','delivery','due_trigger','advance_minor'])<>'{}'::jsonb then raise exception 'Invalid quote line' using errcode='22023';end if;
 i:=(l->>'id')::uuid;
 if i is null or i=any(ids) or l->>'format' is null or l->>'format' not in ('manga','light_novel')
 or coalesce(length(trim(l->>'title')),0) not between 1 and 200 or coalesce(length(trim(l->>'edition')),0) not between 1 and 200 or coalesce(length(trim(l->>'language')),0) not between 1 and 80
 or coalesce(length(trim(l->>'scope')),0) not between 1 and 2000 or coalesce(length(trim(l->>'delivery')),0) not between 1 and 2000
 or coalesce(length(trim(l->>'due_trigger')),0) not between 1 and 2000
 or coalesce(l->>'quantity','') !~ '^[1-9][0-9]{0,5}$' or coalesce(l->>'amount_minor','') !~ '^[1-9][0-9]{0,10}$' or coalesce(l->>'advance_minor','') !~ '^(0|[1-9][0-9]{0,10})$' then raise exception 'Invalid quote line' using errcode='22023';end if;
 ids:=array_append(ids,i);q:=(l->>'quantity')::bigint;amount:=(l->>'amount_minor')::bigint;method:=l->>'method';
 if method is null or method not in ('fixed','per_accepted_unit') then raise exception 'Choose negotiated compensation' using errcode='22023';end if;
 if p_medium='digital' then
 if q<>1 or method<>'fixed' or coalesce(length(trim(l->>'holder')),0) not between 1 and 500 or coalesce(length(trim(l->>'evidence')),0) not between 1 and 2000
 or coalesce(l->>'rights_start','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or coalesce(l->>'rights_end','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
 or jsonb_typeof(l->'promotion') is distinct from 'boolean' or coalesce(length(l->>'restrictions'),0)>2000 then raise exception 'Digital license requires exact claimed rights' using errcode='22023';end if;
 start_date:=(l->>'rights_start')::date;end_date:=(l->>'rights_end')::date;
 if end_date<=start_date then raise exception 'Invalid rights period' using errcode='22023';end if;
 elsif p_medium='physical' then
 if l ?| array['rights_start','rights_end','promotion'] then raise exception 'Physical quotation cannot imply digital rights' using errcode='22023';end if;
 if coalesce(length(trim(l->>'holder')),0) not between 1 and 500 or coalesce(length(trim(l->>'evidence')),0) not between 1 and 2000 then raise exception 'Identify legitimate physical source' using errcode='22023';end if;
 else raise exception 'Invalid medium' using errcode='22023';end if;
 if method='per_accepted_unit' then amount:=amount*q;end if;
 if amount>1000000000000 or (l->>'advance_minor')::bigint>amount then raise exception 'Invalid total or advance' using errcode='22023';end if;
 total:=total+amount;
 end loop;
 return total;
end $$;
create function loxada_acquisition.open_inquiry(p_id uuid,p_publisher uuid,p_medium text,p_subject text,p_scope text) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account; s loxada_manga.account; x loxada_acquisition.inquiry;
begin
 a:=loxada_submission.actor();
 if a.id is null or a.role not in ('administrator','publisher') or (a.role='publisher' and a.id is distinct from p_publisher) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into s from loxada_manga.account where id=p_publisher and role='publisher' and active for share;
 if s.id is null then raise exception 'Publisher unavailable' using errcode='42501';end if;
 if p_id is null or p_medium is null or p_medium not in ('digital','physical') or coalesce(length(trim(p_subject)),0) not between 1 and 200 or coalesce(length(trim(p_scope)),0) not between 1 and 4000 then raise exception 'Invalid inquiry' using errcode='22023';end if;
 insert into loxada_acquisition.inquiry(id,publisher_id,opened_by,medium,subject,initial_scope) values(p_id,s.id,a.id,p_medium,trim(p_subject),trim(p_scope)) on conflict(id) do nothing;
 select * into x from loxada_acquisition.inquiry where id=p_id;
 if x.publisher_id<>s.id or x.opened_by<>a.id or x.medium<>p_medium or x.subject<>trim(p_subject) or x.initial_scope<>trim(p_scope) then raise exception 'Inquiry replay mismatch' using errcode='22023';end if;
 return p_id;
end $$;
create function loxada_acquisition.command(p_inquiry uuid,p_expected integer,p_operation uuid,p_action text,p_quote jsonb,p_note text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account; x loxada_acquisition.inquiry; e loxada_acquisition.event; q loxada_acquisition.event; old loxada_acquisition.event; n integer; st text; qr integer; v_note text:=trim(coalesce(p_note,''));
begin
 a:=loxada_submission.actor();
 if a.id is null or a.role not in ('administrator','publisher') then raise exception 'Not authorized' using errcode='42501';end if;
 select * into x from loxada_acquisition.inquiry where id=p_inquiry for update;
 if x.id is null or (a.role='publisher' and x.publisher_id<>a.id) then raise exception 'Not authorized' using errcode='42501';end if;
 perform 1 from loxada_manga.account where id=x.publisher_id and active and role='publisher' for share;
 if not found then raise exception 'Publisher unavailable' using errcode='42501';end if;
 perform 1 from loxada_manga.account where id=a.id and active for share;
 if not found or loxada_enrollment.subject() is null then raise exception 'Not authorized' using errcode='42501';end if;
 if p_operation is null or p_expected is null or p_expected<0 or p_action is null or length(v_note)>4000 then raise exception 'Invalid action' using errcode='22023';end if;
 select * into old from loxada_acquisition.event where actor_id=a.id and operation=p_operation;
 if found then
 if old.inquiry_id<>x.id or old.expected<>p_expected or old.action<>p_action or old.quote is distinct from p_quote or old.note<>v_note then raise exception 'Changed replay' using errcode='22023';end if;
 return jsonb_build_object('revision',old.revision,'state',old.state,'quote_revision',old.quote_revision);
 end if;
 select * into e from loxada_acquisition.event where inquiry_id=x.id order by revision desc limit 1;
 n:=coalesce(e.revision,0)+1;st:=coalesce(e.state,'open');qr:=e.quote_revision;
 if p_expected<>n-1 then raise exception 'Inquiry changed' using errcode='40001';end if;
 if st='closed' then raise exception 'Inquiry closed' using errcode='42501';end if;
 if qr is not null then select * into q from loxada_acquisition.event where inquiry_id=x.id and revision=qr;end if;
 if p_action='offer' then
 perform loxada_acquisition.quote_total(p_quote,x.medium);
 if (p_quote->>'valid_until')::timestamptz<=clock_timestamp() then raise exception 'Quotation expired' using errcode='22023';end if;
 st:='offered';qr:=n;
 elsif p_quote is not null then raise exception 'Unexpected quotation' using errcode='22023';
 elsif p_action='message' and v_note<>'' then null;
 elsif p_action in ('agree','decline') and st='offered' and q.actor_id is distinct from a.id
 and exists(select 1 from loxada_manga.account z where z.id=q.actor_id and z.role<>a.role and z.active) then
 if p_action='agree' and (q.quote->>'valid_until')::timestamptz<=clock_timestamp() then raise exception 'Quotation expired' using errcode='22023';end if;
 st:=case when p_action='agree' then 'agreed' else 'declined' end;
 elsif p_action='withdraw' and st in ('offered','agreed') and v_note<>'' then st:='withdrawn';
 elsif p_action='close' and v_note<>'' then st:='closed';
 else raise exception 'Action unavailable' using errcode='42501';end if;
 insert into loxada_acquisition.event(inquiry_id,revision,actor_id,operation,expected,action,state,quote_revision,quote,note) values(x.id,n,a.id,p_operation,p_expected,p_action,st,qr,p_quote,v_note);
 return jsonb_build_object('revision',n,'state',st,'quote_revision',qr);
end $$;
create function loxada_acquisition.workspace(p_id uuid default null,p_after uuid default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_manga.account; x loxada_acquisition.inquiry; e loxada_acquisition.event;q loxada_acquisition.event;r jsonb;
begin
 a:=loxada_submission.actor();if a.id is null or a.role not in ('administrator','publisher') then raise exception 'Not authorized' using errcode='42501';end if;
 if p_id is null then
 select coalesce(jsonb_agg(to_jsonb(z) order by z.id),'[]'::jsonb) into r from(select i.id,i.subject,i.medium,b.display_name publisher,coalesce(ev.state,'open') state,coalesce(ev.revision,0) revision
 from loxada_acquisition.inquiry i join loxada_manga.account b on b.id=i.publisher_id left join lateral(select state,revision from loxada_acquisition.event where inquiry_id=i.id order by revision desc limit 1) ev on true
 where (a.role='administrator' or i.publisher_id=a.id) and (p_after is null or i.id>p_after) order by i.id limit 50)z;
 return jsonb_build_object('actor',a.id,'rows',r,'publishers',case when a.role='administrator' then coalesce((select jsonb_agg(to_jsonb(z)) from(select id,display_name from loxada_manga.account where role='publisher' and active order by display_name,id limit 100)z),'[]'::jsonb) else '[]'::jsonb end);
 end if;
 select * into x from loxada_acquisition.inquiry where id=p_id;
 if x.id is null or (a.role='publisher' and x.publisher_id<>a.id) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into e from loxada_acquisition.event where inquiry_id=x.id order by revision desc limit 1;
 select * into q from loxada_acquisition.event where inquiry_id=x.id and revision=e.quote_revision;
 return jsonb_build_object('id',x.id,'subject',x.subject,'medium',x.medium,'scope',x.initial_scope,'publisher',(select display_name from loxada_manga.account where id=x.publisher_id),'actor',a.id,'role',a.role,'revision',coalesce(e.revision,0),'state',coalesce(e.state,'open'),'quote',q.quote,'quote_revision',q.revision,'quote_actor',q.actor_id,'quote_role',(select role from loxada_manga.account where id=q.actor_id),'expired',coalesce((q.quote->>'valid_until')::timestamptz<=statement_timestamp(),false),'total_minor',case when q.quote is not null then loxada_acquisition.quote_total(q.quote,x.medium) else null end,
 'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.revision desc) from(select z.revision,z.action,z.state,z.quote_revision,z.quote,z.note,z.recorded_at,b.display_name actor from loxada_acquisition.event z join loxada_manga.account b on b.id=z.actor_id where inquiry_id=x.id order by revision desc limit 100)h),'[]'::jsonb));
end $$;
create function public.ml_inquiry_open(p_id uuid,p_publisher uuid,p_medium text,p_subject text,p_scope text) returns uuid language sql security invoker set search_path=pg_catalog as $$select loxada_acquisition.open_inquiry(p_id,p_publisher,p_medium,p_subject,p_scope)$$;
create function public.ml_inquiry_command(p_inquiry uuid,p_expected integer,p_operation uuid,p_action text,p_quote jsonb,p_note text) returns jsonb language sql security invoker set search_path=pg_catalog as $$select loxada_acquisition.command(p_inquiry,p_expected,p_operation,p_action,p_quote,p_note)$$;
create function public.ml_inquiry_workspace(p_id uuid default null,p_after uuid default null) returns jsonb language sql stable security invoker set search_path=pg_catalog as $$select loxada_acquisition.workspace(p_id,p_after)$$;
revoke all on all functions in schema loxada_acquisition from public,anon,authenticated,service_role;
revoke all on function public.ml_inquiry_open(uuid,uuid,text,text,text),public.ml_inquiry_command(uuid,integer,uuid,text,jsonb,text),public.ml_inquiry_workspace(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function loxada_acquisition.open_inquiry(uuid,uuid,text,text,text),loxada_acquisition.command(uuid,integer,uuid,text,jsonb,text),loxada_acquisition.workspace(uuid,uuid),public.ml_inquiry_open(uuid,uuid,text,text,text),public.ml_inquiry_command(uuid,integer,uuid,text,jsonb,text),public.ml_inquiry_workspace(uuid,uuid) to authenticated;