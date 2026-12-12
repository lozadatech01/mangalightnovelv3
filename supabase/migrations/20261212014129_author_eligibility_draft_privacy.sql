-- Keep private drafts private even after withdrawal; staff queue includes submitted applications only.
create or replace function loxada_eligibility.workspace(p_author uuid default null,p_after uuid default null)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare a loxada_manga.account%rowtype; target uuid; result jsonb;
begin
 select * into a from loxada_manga.account where auth_id=loxada_enrollment.subject() and active;
 if a.id is null or a.role not in ('author','administrator') then raise exception 'Not authorized' using errcode='42501'; end if;
 if a.role='author' and p_author is not null and p_author<>a.id then raise exception 'Not authorized' using errcode='42501'; end if;
 target:=case when a.role='author' then a.id else p_author end;
 if target is not null then
  if not exists(select 1 from loxada_manga.account where id=target and role='author') then raise exception 'Not authorized' using errcode='42501'; end if;
  select jsonb_build_object('author_id',x.id,'display_name',x.display_name,'active',x.active,'revision',coalesce(e.revision,0),'state',coalesce(e.state,'none'),'eligible',loxada_eligibility.eligible(x.id),
   'evidence',case when a.role='administrator' and ev.action is distinct from 'submit' then '' else coalesce(ev.evidence,'') end,
   'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.revision desc) from (select revision,action,state,note,evidence_revision,recorded_at from loxada_eligibility.event where author_id=x.id and (a.role='author' or action<>'draft') order by revision desc limit 100) h),'[]'::jsonb))
  into result from loxada_manga.account x left join lateral(select * from loxada_eligibility.event where author_id=x.id order by revision desc limit 1)e on true left join loxada_eligibility.event ev on ev.author_id=x.id and ev.revision=e.evidence_revision where x.id=target;
  return result;
 end if;
 select coalesce(jsonb_agg(to_jsonb(q) order by q.author_id),'[]'::jsonb) into result
 from (select x.id author_id,x.display_name,x.active,e.state,e.revision,e.recorded_at
 from loxada_manga.account x join lateral(select state,revision,recorded_at from loxada_eligibility.event where author_id=x.id order by revision desc limit 1)e on true
 where x.role='author' and e.state<>'draft' and exists(select 1 from loxada_eligibility.event s where s.author_id=x.id and s.action='submit') and (p_after is null or x.id>p_after) order by x.id limit 50) q;
 return result;
end $$;
revoke all on function loxada_eligibility.workspace(uuid,uuid) from public,anon,authenticated,service_role;