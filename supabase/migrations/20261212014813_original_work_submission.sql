-- FR-ML02 / CMD11 / D13 / I03 / I07: initial original-work proposals.
create schema loxada_submission;
revoke all on schema loxada_submission from public,anon,authenticated,service_role;
grant usage on schema loxada_submission to authenticated;
create table loxada_submission.work (
 id uuid primary key, author_id uuid not null references loxada_manga.account(id),
 created_at timestamptz not null default clock_timestamp()
);
create index on loxada_submission.work(author_id,id);
create table loxada_submission.asset (
 id uuid primary key,work_id uuid not null references loxada_submission.work(id),kind text not null check(kind in ('image','text')),
 mime text not null check(mime in ('image/jpeg','image/png','image/webp','text/plain')),
 filename text not null check(length(filename) between 1 and 255),bytes bigint not null check(bytes between 1 and 10485760),
 path text not null unique,created_at timestamptz not null default clock_timestamp(),
 check((kind='text')=(mime='text/plain'))
);
create index on loxada_submission.asset(work_id,id);
create table loxada_submission.event (
 work_id uuid not null references loxada_submission.work(id), revision int not null check(revision>0),
 actor_id uuid not null references loxada_manga.account(id),operation uuid not null,expected int not null,
 action text not null check(action in ('save','submit','review','correct','suitable','reject','withdraw')),
 state text not null check(state in ('draft','submitted','under_review','correction_requested','suitable','rejected','withdrawn')),
 manifest jsonb not null, note text not null default '',target text not null default '',
 recorded_at timestamptz not null default clock_timestamp(),primary key(work_id,revision),unique(actor_id,operation)
);
alter table loxada_submission.work enable row level security;
alter table loxada_submission.asset enable row level security;
alter table loxada_submission.event enable row level security;
revoke all on all tables in schema loxada_submission from public,anon,authenticated,service_role;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('ml-originals','ml-originals',false,10485760,array['image/jpeg','image/png','image/webp','text/plain']);
create function loxada_submission.actor() returns loxada_manga.account
language sql stable security invoker set search_path=pg_catalog as $$
select a from loxada_manga.account a where a.auth_id=loxada_enrollment.subject() and a.active
$$;
create function loxada_submission.ready(p_id uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
select exists(select 1 from loxada_submission.asset a join storage.objects o on o.bucket_id='ml-originals' and o.name=a.path
where a.id=p_id and o.metadata->>'mimetype'=a.mime and (case when o.metadata->>'size' ~ '^[0-9]{1,12}$' then (o.metadata->>'size')::bigint else 0 end)=a.bytes)
$$;
create function loxada_submission.manifest_assets(p_manifest jsonb) returns setof uuid
language sql immutable set search_path=pg_catalog as $$
select (p_manifest->>'cover')::uuid where coalesce(p_manifest->>'cover','')<>''
union all
select v::uuid from jsonb_array_elements(coalesce(p_manifest->'chapters','[]'::jsonb)) c cross join lateral jsonb_array_elements_text(c->'assets') v
$$;
create function loxada_submission.storage_access(p_path text,p_write boolean) returns boolean
language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_manga.account; x loxada_submission.asset; w loxada_submission.work; e loxada_submission.event;
begin
 a:=loxada_submission.actor();if a.id is null then return false;end if;
 select * into x from loxada_submission.asset where path=p_path;
 if x.id is null then return false;end if;
 select * into w from loxada_submission.work where id=x.work_id;
 if a.role='author' and w.author_id=a.id then
  if not p_write then return true;end if;
  select * into e from loxada_submission.event where work_id=w.id order by revision desc limit 1;
  return coalesce(e.state,'draft') in ('draft','correction_requested','withdrawn','rejected');
 end if;
 if a.role='administrator' and not p_write then
  return exists(select 1 from loxada_submission.event z where z.work_id=w.id and z.action='submit' and x.id in(select loxada_submission.manifest_assets(z.manifest)));
 end if;
 return false;
end $$;
create policy ml_original_insert on storage.objects for insert to authenticated with check(bucket_id='ml-originals' and loxada_submission.storage_access(name,true));
create policy ml_original_select on storage.objects for select to authenticated using(bucket_id='ml-originals' and loxada_submission.storage_access(name,false));
create function loxada_submission.new_work(p_id uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account;
begin
 a:=loxada_submission.actor();if a.id is null or a.role<>'author' or p_id is null then raise exception 'Not authorized' using errcode='42501';end if;
 insert into loxada_submission.work(id,author_id) values(p_id,a.id) on conflict(id) do nothing;
 if not exists(select 1 from loxada_submission.work where id=p_id and author_id=a.id) then raise exception 'Not authorized' using errcode='42501';end if;
 return p_id;
end $$;
create function loxada_submission.reserve(p_work uuid,p_asset uuid,p_mime text,p_filename text,p_bytes bigint) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account; w loxada_submission.work; x loxada_submission.asset; st text;
begin
 a:=loxada_submission.actor();if a.id is null or a.role<>'author' then raise exception 'Not authorized' using errcode='42501';end if;
 select * into w from loxada_submission.work where id=p_work and author_id=a.id for update;
 if w.id is null then raise exception 'Not authorized' using errcode='42501';end if;
 select state into st from loxada_submission.event where work_id=w.id order by revision desc limit 1;
 if coalesce(st,'draft') not in ('draft','correction_requested','withdrawn','rejected') then raise exception 'Work not editable' using errcode='42501';end if;
 if p_asset is null or p_mime is null or p_mime not in ('image/jpeg','image/png','image/webp','text/plain') or p_filename is null or length(trim(p_filename)) not between 1 and 255 or p_bytes is null or p_bytes not between 1 and 10485760 then raise exception 'Invalid file' using errcode='22023';end if;
 insert into loxada_submission.asset(id,work_id,kind,mime,filename,bytes,path) values(p_asset,w.id,case when p_mime='text/plain' then 'text' else 'image' end,p_mime,trim(p_filename),p_bytes,w.id::text||'/'||p_asset::text) on conflict(id) do nothing;
 select * into x from loxada_submission.asset where id=p_asset;
 if x.work_id<>w.id or x.mime<>p_mime or x.filename<>trim(p_filename) or x.bytes<>p_bytes then raise exception 'Asset reservation mismatch' using errcode='22023';end if;
 return jsonb_build_object('id',x.id,'path',x.path,'ready',loxada_submission.ready(x.id));
end $$;
create function loxada_submission.validate(p_work uuid,p_manifest jsonb,p_complete boolean) returns void
language plpgsql stable set search_path=pg_catalog as $$
declare c jsonb; x uuid; kind text; fmt text; seq int:=0; ids uuid[]:='{}'; chapter_ids uuid[]:='{}'; n int; cid uuid;
begin
 if p_manifest is null or jsonb_typeof(p_manifest)<>'object' or pg_column_size(p_manifest)>250000 or (p_manifest - array['title','format','creator','synopsis','rights','cover','chapters'])<>'{}'::jsonb then raise exception 'Invalid work details' using errcode='22023';end if;
 fmt:=p_manifest->>'format';
 if fmt is null or fmt not in ('manga','light_novel') or jsonb_typeof(p_manifest->'chapters') is distinct from 'array' or length(coalesce(p_manifest->>'title',''))>200 or length(coalesce(p_manifest->>'creator',''))>300 or length(coalesce(p_manifest->>'synopsis',''))>8000 or length(coalesce(p_manifest->>'rights',''))>8000 or jsonb_array_length(p_manifest->'chapters')>200 then raise exception 'Invalid work details' using errcode='22023';end if;
 if p_complete and (trim(coalesce(p_manifest->>'title',''))='' or trim(coalesce(p_manifest->>'creator',''))='' or trim(coalesce(p_manifest->>'synopsis',''))='' or trim(coalesce(p_manifest->>'rights',''))='' or coalesce(p_manifest->>'cover','')='' or jsonb_array_length(p_manifest->'chapters')=0) then raise exception 'Complete title, creator, synopsis, rights evidence, cover and chapters' using errcode='22023';end if;
 if coalesce(p_manifest->>'cover','')<>'' then
 x:=(p_manifest->>'cover')::uuid;
 if not exists(select 1 from loxada_submission.asset where id=x and work_id=p_work and kind='image') then raise exception 'Invalid cover' using errcode='22023';end if;
 ids:=array_append(ids,x);
 end if;
 for c in select * from jsonb_array_elements(p_manifest->'chapters') loop
 if jsonb_typeof(c)<>'object' or (c-array['id','label','assets'])<>'{}'::jsonb or jsonb_typeof(c->'assets') is distinct from 'array' or length(coalesce(c->>'label',''))>200 or jsonb_array_length(c->'assets')>300 then raise exception 'Invalid chapter' using errcode='22023';end if;
 cid:=(c->>'id')::uuid;
 if cid is null or cid=any(chapter_ids) then raise exception 'Duplicate or missing chapter identity' using errcode='22023';end if;
 chapter_ids:=array_append(chapter_ids,cid);n:=0;
 if p_complete and (trim(coalesce(c->>'label',''))='' or jsonb_array_length(c->'assets')=0) then raise exception 'Complete every chapter' using errcode='22023';end if;
 for x in select value::uuid from jsonb_array_elements_text(c->'assets') loop
 n:=n+1;
 select a.kind into kind from loxada_submission.asset a where a.id=x and a.work_id=p_work;
 if kind is null or x=any(ids) or (fmt='manga' and kind<>'image') or (fmt='light_novel' and ((n=1 and kind<>'text') or (n>1 and kind<>'image'))) then raise exception 'Invalid or duplicate chapter asset' using errcode='22023';end if;
 ids:=array_append(ids,x);
 end loop;
 end loop;
 if cardinality(ids)>2000 then raise exception 'Too many assets in one proposal' using errcode='22023';end if;
 if p_complete and exists(select 1 from unnest(ids) i where not loxada_submission.ready(i)) then raise exception 'One or more files are not uploaded or verified' using errcode='22023';end if;
end $$;
create function loxada_submission.command(p_work uuid,p_expected int,p_operation uuid,p_action text,p_manifest jsonb,p_note text,p_target text) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account;w loxada_submission.work;e loxada_submission.event;old loxada_submission.event; st text; m jsonb;rev int; note text:=trim(coalesce(p_note,''));target text:=trim(coalesce(p_target,''));
begin
 a:=loxada_submission.actor();if a.id is null or a.role not in ('author','administrator') then raise exception 'Not authorized' using errcode='42501';end if;
 perform 1 from loxada_manga.account where id=a.id and active for share;
 if not found or loxada_enrollment.subject() is null then raise exception 'Not authorized' using errcode='42501';end if;
 select * into w from loxada_submission.work where id=p_work for update;
 if w.id is null or (a.role='author' and w.author_id<>a.id) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_operation is null or p_expected is null or p_expected<0 or p_action is null or length(note)>4000 or length(target)>200 then raise exception 'Invalid action' using errcode='22023';end if;
 select * into old from loxada_submission.event where actor_id=a.id and operation=p_operation;
 if found then
 if old.work_id<>p_work or old.expected<>p_expected or old.action<>p_action or old.note<>note or old.target<>target or (p_action in ('save','submit') and old.manifest is distinct from p_manifest) then raise exception 'Changed replay' using errcode='22023';end if;
 return jsonb_build_object('revision',old.revision,'state',old.state);
 end if;
 select * into e from loxada_submission.event where work_id=w.id order by revision desc limit 1;
 rev:=coalesce(e.revision,0)+1;st:=coalesce(e.state,'draft');m:=e.manifest;
 if p_expected<>rev-1 then raise exception 'Work changed; refresh' using errcode='40001';end if;
 if a.role='author' then
 if p_action in ('save','submit') and st in ('draft','correction_requested','withdrawn','rejected') and note='' and target='' then
 if p_action='submit' then
 perform pg_advisory_xact_lock(hashtextextended('loxada:author-eligibility:'||a.id::text,0));
 if not loxada_eligibility.eligible(a.id) then raise exception 'Author eligibility required' using errcode='42501';end if;
 end if;
 perform loxada_submission.validate(w.id,p_manifest,p_action='submit');m:=p_manifest;
 st:=case when p_action='submit' then 'submitted' else 'draft' end;
 elsif p_action='withdraw' and st in ('submitted','under_review','correction_requested') and note<>'' and p_manifest is null and target='' then st:='withdrawn';
 else raise exception 'Action unavailable' using errcode='42501';end if;
 else
 if p_manifest is not null or st not in ('submitted','under_review') then raise exception 'Action unavailable' using errcode='42501';end if;
 if p_action='review' and st='submitted' and note='' and target='' then st:='under_review';
 elsif p_action in ('correct','suitable','reject') and note<>'' then
 if p_action='correct' then
 if target not in ('metadata','cover') and not exists(select 1 from jsonb_array_elements(m->'chapters') c where c->>'id'=target) then raise exception 'Select affected scope' using errcode='22023';end if;
 st:='correction_requested';
 else
 if target<>'' then raise exception 'Unexpected target' using errcode='22023';end if;
 if p_action='suitable' then perform loxada_submission.validate(w.id,m,true);end if;
 st:=case when p_action='suitable' then 'suitable' else 'rejected' end;
 end if;
 else raise exception 'Action unavailable' using errcode='42501';end if;
 end if;
 insert into loxada_submission.event(work_id,revision,actor_id,operation,expected,action,state,manifest,note,target) values(w.id,rev,a.id,p_operation,p_expected,p_action,st,m,note,target);
 return jsonb_build_object('revision',rev,'state',st);
end $$;
create function loxada_submission.workspace(p_work uuid default null,p_after uuid default null) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_manga.account;w loxada_submission.work;e loxada_submission.event;r jsonb; m jsonb;
begin
 a:=loxada_submission.actor();if a.id is null or a.role not in ('author','administrator') then raise exception 'Not authorized' using errcode='42501';end if;
 if p_work is null then
 select coalesce(jsonb_agg(to_jsonb(q) order by q.id),'[]'::jsonb) into r from (
 select w0.id,ac.display_name author,coalesce(ev.manifest->>'title','Untitled work') title,coalesce(ev.state,'draft') state,coalesce(ev.revision,0) revision
 from loxada_submission.work w0 join loxada_manga.account ac on ac.id=w0.author_id
 left join lateral(select * from loxada_submission.event z where z.work_id=w0.id and (a.role='author' or z.action<>'save') order by revision desc limit 1) ev on true
 where (p_after is null or w0.id>p_after) and ((a.role='author' and w0.author_id=a.id) or (a.role='administrator' and exists(select 1 from loxada_submission.event z where z.work_id=w0.id and z.action='submit')))
 order by w0.id limit 50)q;return r;
 end if;
 select * into w from loxada_submission.work where id=p_work;
 if w.id is null or (a.role='author' and w.author_id<>a.id) or (a.role='administrator' and not exists(select 1 from loxada_submission.event where work_id=w.id and action='submit')) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into e from loxada_submission.event where work_id=w.id and (a.role='author' or action<>'save') order by revision desc limit 1;
 m:=coalesce(e.manifest,'{"title":"","format":"manga","creator":"","synopsis":"","rights":"","cover":"","chapters":[]}'::jsonb);
 return jsonb_build_object('id',w.id,'author',(select display_name from loxada_manga.account where id=w.author_id),'state',coalesce(e.state,'draft'),'revision',coalesce(e.revision,0),'manifest',m,'eligible',case when a.role='author' then loxada_eligibility.eligible(a.id) else null end,
 'assets',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'filename',x.filename,'mime',x.mime,'path',x.path,'ready',loxada_submission.ready(x.id)) order by x.created_at) from loxada_submission.asset x where x.work_id=w.id and (a.role='author' or x.id in(select loxada_submission.manifest_assets(m)))),'[]'::jsonb),
 'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.revision desc) from(select revision,state,note,target,recorded_at from loxada_submission.event where work_id=w.id and (a.role='author' or action<>'save') order by revision desc limit 100) h),'[]'::jsonb));
end $$;
create function public.ml_work_new(p_id uuid) returns uuid language sql security invoker set search_path=pg_catalog as $$select loxada_submission.new_work(p_id)$$;
create function public.ml_work_asset(p_work uuid,p_asset uuid,p_mime text,p_filename text,p_bytes bigint) returns jsonb language sql security invoker set search_path=pg_catalog as $$select loxada_submission.reserve(p_work,p_asset,p_mime,p_filename,p_bytes)$$;
create function public.ml_work_command(p_work uuid,p_expected int,p_operation uuid,p_action text,p_manifest jsonb,p_note text,p_target text) returns jsonb language sql security invoker set search_path=pg_catalog as $$select loxada_submission.command(p_work,p_expected,p_operation,p_action,p_manifest,p_note,p_target)$$;
create function public.ml_work_workspace(p_work uuid default null,p_after uuid default null) returns jsonb language sql stable security invoker set search_path=pg_catalog as $$select loxada_submission.workspace(p_work,p_after)$$;
revoke all on all functions in schema loxada_submission from public,anon,authenticated,service_role;
revoke all on function public.ml_work_new(uuid),public.ml_work_asset(uuid,uuid,text,text,bigint),public.ml_work_command(uuid,int,uuid,text,jsonb,text,text),public.ml_work_workspace(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function loxada_submission.storage_access(text,boolean),loxada_submission.new_work(uuid),loxada_submission.reserve(uuid,uuid,text,text,bigint),loxada_submission.command(uuid,int,uuid,text,jsonb,text,text),loxada_submission.workspace(uuid,uuid),public.ml_work_new(uuid),public.ml_work_asset(uuid,uuid,text,text,bigint),public.ml_work_command(uuid,int,uuid,text,jsonb,text,text),public.ml_work_workspace(uuid,uuid) to authenticated;