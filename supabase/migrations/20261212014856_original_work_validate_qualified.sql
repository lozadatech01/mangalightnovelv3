create or replace function loxada_submission.validate(p_work uuid,p_manifest jsonb,p_complete boolean) returns void
language plpgsql stable set search_path=pg_catalog as $$
declare c jsonb; x uuid; kind text; fmt text; seq int:=0; ids uuid[]:='{}'; chapter_ids uuid[]:='{}'; n int; cid uuid;
begin
 if p_manifest is null or jsonb_typeof(p_manifest)<>'object' or pg_column_size(p_manifest)>250000 or (p_manifest - array['title','format','creator','synopsis','rights','cover','chapters'])<>'{}'::jsonb then raise exception 'Invalid work details' using errcode='22023';end if;
 fmt:=p_manifest->>'format';
 if fmt is null or fmt not in ('manga','light_novel') or jsonb_typeof(p_manifest->'chapters') is distinct from 'array' or length(coalesce(p_manifest->>'title',''))>200 or length(coalesce(p_manifest->>'creator',''))>300 or length(coalesce(p_manifest->>'synopsis',''))>8000 or length(coalesce(p_manifest->>'rights',''))>8000 or jsonb_array_length(p_manifest->'chapters')>200 then raise exception 'Invalid work details' using errcode='22023';end if;
 if p_complete and (trim(coalesce(p_manifest->>'title',''))='' or trim(coalesce(p_manifest->>'creator',''))='' or trim(coalesce(p_manifest->>'synopsis',''))='' or trim(coalesce(p_manifest->>'rights',''))='' or coalesce(p_manifest->>'cover','')='' or jsonb_array_length(p_manifest->'chapters')=0) then raise exception 'Complete title, creator, synopsis, rights evidence, cover and chapters' using errcode='22023';end if;
 if coalesce(p_manifest->>'cover','')<>'' then
 x:=(p_manifest->>'cover')::uuid;
 if not exists(select 1 from loxada_submission.asset a where a.id=x and a.work_id=p_work and a.kind='image') then raise exception 'Invalid cover' using errcode='22023';end if;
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
