-- FR-04 / CMD03 / D05 / I03 / L04: private Author eligibility evidence.
create schema loxada_eligibility;
revoke all on schema loxada_eligibility from public,anon,authenticated,service_role;
grant usage on schema loxada_eligibility to authenticated;
create table loxada_eligibility.event (
 author_id uuid not null references loxada_manga.account(id),
 revision integer not null check(revision>0),
 actor_id uuid not null references loxada_manga.account(id),
 operation_id uuid not null,
 expected_revision integer not null check(expected_revision>=0),
 action text not null check(action in ('draft','submit','start_review','request_correction','approve','reject','withdraw','restrict')),
 state text not null check(state in ('draft','submitted','under_review','correction_requested','approved','rejected','withdrawn','restricted')),
 evidence text not null check(length(evidence)<=8000),
 note text not null check(length(note)<=4000),
 evidence_revision integer not null check(evidence_revision>0 and evidence_revision<=revision),
 recorded_at timestamptz not null default clock_timestamp(),
 primary key(author_id,revision),unique(actor_id,operation_id),
 foreign key(author_id,evidence_revision) references loxada_eligibility.event(author_id,revision)
);
alter table loxada_eligibility.event enable row level security;
revoke all on loxada_eligibility.event from public,anon,authenticated,service_role;
create index eligibility_actor on loxada_eligibility.event(actor_id);
create function loxada_eligibility.eligible(p_author uuid) returns boolean
language sql stable set search_path=pg_catalog as $$
select exists(select 1 from loxada_manga.account a where a.id=p_author and a.active and a.role='author')
and coalesce((select e.state='approved' from loxada_eligibility.event e where e.author_id=p_author order by revision desc limit 1),false)
$$;
create function loxada_eligibility.command(p_author uuid,p_expected integer,p_operation uuid,p_action text,p_evidence text,p_note text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare a loxada_manga.account%rowtype; target loxada_manga.account%rowtype;
 last_event loxada_eligibility.event%rowtype; prior loxada_eligibility.event%rowtype;
 v_state text; v_rev integer; v_evidence_rev integer; v_evidence text:=trim(coalesce(p_evidence,'')); v_note text:=trim(coalesce(p_note,''));
begin
 select * into a from loxada_manga.account where auth_id=loxada_enrollment.subject() and active for share;
 if a.id is null or a.role not in ('author','administrator') or (a.role='author' and a.id is distinct from p_author) then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_author is null or p_expected is null or p_expected<0 or p_operation is null or p_action is null or length(v_evidence)>8000 or length(v_note)>4000 then raise exception 'Invalid application input' using errcode='22023'; end if;
 -- Serialize revisions per applicant without locking the actor row first for authors.
 perform pg_advisory_xact_lock(hashtextextended('loxada:author-eligibility:'||p_author::text,0));
 select * into target from loxada_manga.account where id=p_author and role='author' and active for share;
 if target.id is null then raise exception 'Not authorized' using errcode='42501'; end if;
 select * into prior from loxada_eligibility.event where actor_id=a.id and operation_id=p_operation;
 if found then
  if prior.author_id<>p_author or prior.expected_revision<>p_expected or prior.action<>p_action or prior.evidence<>v_evidence or prior.note<>v_note then raise exception 'Operation already used with different input' using errcode='22023'; end if;
  return jsonb_build_object('revision',prior.revision,'state',prior.state);
 end if;
 select * into last_event from loxada_eligibility.event where author_id=p_author order by revision desc limit 1;
 v_rev:=coalesce(last_event.revision,0)+1;
 if p_expected<>v_rev-1 then raise exception 'Application changed; refresh before continuing' using errcode='40001'; end if;
 v_state:=coalesce(last_event.state,'none');
 v_evidence_rev:=coalesce(last_event.evidence_revision,v_rev);
 if a.role='author' then
  if p_action in ('draft','submit') and v_state in ('none','draft','correction_requested','withdrawn','rejected','restricted') then
   if v_note<>'' or (p_action='submit' and v_evidence='') then raise exception 'Provide application evidence' using errcode='22023'; end if;
   v_state:=case when p_action='submit' then 'submitted' else 'draft' end; v_evidence_rev:=v_rev;
  elsif p_action='withdraw' and v_state in ('draft','submitted','under_review','correction_requested') and v_evidence='' and v_note<>'' then
   v_state:='withdrawn';
  else raise exception 'Action unavailable for this application' using errcode='42501'; end if;
 else
  if v_evidence<>'' then raise exception 'Review cannot replace applicant evidence' using errcode='22023'; end if;
  if p_action='start_review' and v_state='submitted' and v_note='' then v_state:='under_review';
  elsif p_action in ('request_correction','approve','reject') and v_state in ('submitted','under_review') and v_note<>'' then
   v_state:=case p_action when 'request_correction' then 'correction_requested' when 'approve' then 'approved' else 'rejected' end;
  elsif p_action='restrict' and v_state='approved' and v_note<>'' then v_state:='restricted';
  else raise exception 'Action unavailable for this application' using errcode='42501'; end if;
 end if;
 insert into loxada_eligibility.event(author_id,revision,actor_id,operation_id,expected_revision,action,state,evidence,note,evidence_revision)
 values(p_author,v_rev,a.id,p_operation,p_expected,p_action,v_state,v_evidence,v_note,v_evidence_rev);
 return jsonb_build_object('revision',v_rev,'state',v_state);
end $$;
create function loxada_eligibility.workspace(p_author uuid default null,p_after uuid default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_manga.account%rowtype; target uuid; result jsonb;
begin
 select * into a from loxada_manga.account where auth_id=loxada_enrollment.subject() and active;
 if a.id is null or a.role not in ('author','administrator') then raise exception 'Not authorized' using errcode='42501'; end if;
 if a.role='author' and p_author is not null and p_author<>a.id then raise exception 'Not authorized' using errcode='42501'; end if;
 target:=case when a.role='author' then a.id else p_author end;
 if target is not null then
  if not exists(select 1 from loxada_manga.account where id=target and role='author') then raise exception 'Not authorized' using errcode='42501'; end if;
  select jsonb_build_object('author_id',x.id,'display_name',x.display_name,'active',x.active,'revision',coalesce(e.revision,0),'state',coalesce(e.state,'none'),'eligible',loxada_eligibility.eligible(x.id),'evidence',coalesce(ev.evidence,''),'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.revision desc) from (select revision,action,state,note,evidence_revision,recorded_at from loxada_eligibility.event where author_id=x.id order by revision desc limit 100) h),'[]'::jsonb))
  into result from loxada_manga.account x left join lateral(select * from loxada_eligibility.event where author_id=x.id order by revision desc limit 1)e on true left join loxada_eligibility.event ev on ev.author_id=x.id and ev.revision=e.evidence_revision where x.id=target;
  return result;
 end if;
 select coalesce(jsonb_agg(to_jsonb(q) order by q.author_id),'[]'::jsonb) into result
 from (select x.id author_id,x.display_name,x.active,e.state,e.revision,e.recorded_at
 from loxada_manga.account x join lateral(select state,revision,recorded_at from loxada_eligibility.event where author_id=x.id order by revision desc limit 1)e on true
 where x.role='author' and e.state<>'draft' and (p_after is null or x.id>p_after) order by x.id limit 50) q;
 return result;
end $$;
-- A private draft is not visible to staff until submitted; later draft revisions remain private.
-- Restrict staff detail on never-submitted applications and hide any current unsubmitted evidence.
create function loxada_eligibility.read_workspace(p_author uuid default null,p_after uuid default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_manga.account%rowtype; r jsonb;
begin
 select * into a from loxada_manga.account where auth_id=loxada_enrollment.subject() and active;
 if a.id is null or a.role not in ('author','administrator') then raise exception 'Not authorized' using errcode='42501'; end if;
 if a.role='administrator' and p_author is not null and not exists(select 1 from loxada_eligibility.event where author_id=p_author and action='submit') then raise exception 'Not authorized' using errcode='42501'; end if;
 r:=loxada_eligibility.workspace(p_author,p_after);
 if a.role='administrator' and p_author is not null and r->>'state'='draft' then r:=jsonb_set(r,'{evidence}','""'::jsonb); end if;
 return r;
end $$;
create function public.author_eligibility_command(p_author uuid,p_expected integer,p_operation uuid,p_action text,p_evidence text,p_note text) returns jsonb
language sql security invoker set search_path=pg_catalog as $$select loxada_eligibility.command(p_author,p_expected,p_operation,p_action,p_evidence,p_note)$$;
create function public.author_eligibility_workspace(p_author uuid default null,p_after uuid default null) returns jsonb
language sql stable security invoker set search_path=pg_catalog as $$select loxada_eligibility.read_workspace(p_author,p_after)$$;
revoke all on all functions in schema loxada_eligibility from public,anon,authenticated,service_role;
revoke all on function public.author_eligibility_command(uuid,integer,uuid,text,text,text),public.author_eligibility_workspace(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function loxada_eligibility.command(uuid,integer,uuid,text,text,text),loxada_eligibility.read_workspace(uuid,uuid),public.author_eligibility_command(uuid,integer,uuid,text,text,text),public.author_eligibility_workspace(uuid,uuid) to authenticated;