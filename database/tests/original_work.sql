-- Rollback metadata fixtures are not actual uploaded bytes.
begin;
do $$
declare au uuid; aa uuid; da uuid; ra uuid; aus uuid:=gen_random_uuid(); ads uuid:=gen_random_uuid(); res uuid:=gen_random_uuid(); w uuid:=gen_random_uuid(); cv uuid:=gen_random_uuid(); p1 uuid:=gen_random_uuid(); p2 uuid:=gen_random_uuid(); ch uuid:=gen_random_uuid(); op uuid:=gen_random_uuid(); m jsonb; r jsonb;
begin
 select id,auth_id into strict au,aa from loxada_manga.account where role='author' and active;
 select auth_id into strict da from loxada_manga.account where role='administrator' and active;
 select auth_id into strict ra from loxada_manga.account where role='reader' and active;
 insert into auth.sessions(id,user_id,created_at) values(aus,aa,clock_timestamp()),(ads,da,clock_timestamp()),(res,ra,clock_timestamp());
 perform set_config('request.jwt.claims',jsonb_build_object('sub',aa,'session_id',aus,'role','authenticated')::text,true);execute 'set local role authenticated';
 perform public.ml_work_new(w);perform public.ml_work_asset(w,cv,'image/png','cover.png',100);perform public.ml_work_asset(w,p1,'image/png','page1.png',100);perform public.ml_work_asset(w,p2,'image/png','page2.png',100);
 m:=jsonb_build_object('title','Original work','format','manga','creator','Creator','synopsis','Synopsis','rights','Evidence reference','cover',cv,'chapters',jsonb_build_array(jsonb_build_object('id',ch,'label','Chapter 1','assets',jsonb_build_array(p2,p1))));
 r:=public.ml_work_command(w,0,op,'save',m,'','');if public.ml_work_command(w,0,op,'save',m,'','')<>r then raise exception 'Replay failed';end if;
 begin perform public.ml_work_command(w,1,gen_random_uuid(),'submit',m,'','');raise exception 'Ineligible author submitted' using errcode='ZX001';exception when insufficient_privilege then null;end;
 perform public.author_eligibility_command(au,0,gen_random_uuid(),'submit','reference','');execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',da,'session_id',ads,'role','authenticated')::text,true);execute 'set local role authenticated';
 if public.ml_work_workspace()<>'[]'::jsonb then raise exception 'Private draft visible';end if;
 begin perform public.ml_work_workspace(w);raise exception 'Private draft detail visible' using errcode='ZX001';exception when insufficient_privilege then null;end;
 perform public.author_eligibility_command(au,1,gen_random_uuid(),'approve','','Reviewed');execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',aa,'session_id',aus,'role','authenticated')::text,true);execute 'set local role authenticated';
 begin perform public.ml_work_command(w,1,gen_random_uuid(),'submit',m,'','');raise exception 'Missing files accepted' using errcode='ZX001';exception when invalid_parameter_value then null;end;execute 'reset role';
 insert into storage.objects(bucket_id,name,metadata) select 'ml-originals',path,jsonb_build_object('size',bytes,'mimetype',mime) from loxada_submission.asset where work_id=w;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',aa,'session_id',aus,'role','authenticated')::text,true);execute 'set local role authenticated';
 perform public.ml_work_command(w,1,gen_random_uuid(),'submit',m,'','');if public.ml_work_workspace(w)->'manifest' is distinct from m then raise exception 'Order not retained';end if;
 begin perform public.ml_work_command(w,2,gen_random_uuid(),'save',m,'','');raise exception 'Submitted work editable' using errcode='ZX001';exception when insufficient_privilege then null;end;execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',da,'session_id',ads,'role','authenticated')::text,true);execute 'set local role authenticated';
 if not loxada_submission.storage_access(w::text||'/'||cv::text,false) then raise exception 'Staff cannot inspect submitted cover';end if;
 perform public.ml_work_command(w,2,gen_random_uuid(),'review',null,'','');perform public.ml_work_command(w,3,gen_random_uuid(),'correct',null,'Review page order',ch::text);execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',aa,'session_id',aus,'role','authenticated')::text,true);execute 'set local role authenticated';
 m:=jsonb_set(m,'{chapters,0,assets}',jsonb_build_array(p1,p2));perform public.ml_work_command(w,4,gen_random_uuid(),'submit',m,'','');execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',da,'session_id',ads,'role','authenticated')::text,true);execute 'set local role authenticated';
 begin perform public.ml_work_command(w,4,gen_random_uuid(),'suitable',null,'Stale','');raise exception 'Stale accepted' using errcode='ZX001';exception when serialization_failure then null;end;
 perform public.ml_work_command(w,5,gen_random_uuid(),'suitable',null,'Reviewed exact proposal','');if public.ml_work_workspace(w)->>'state'<>'suitable' then raise exception 'Review failed';end if;execute 'reset role';
 perform set_config('request.jwt.claims',jsonb_build_object('sub',ra,'session_id',res,'role','authenticated')::text,true);execute 'set local role authenticated';
 begin perform public.ml_work_workspace(w);raise exception 'Reader saw private work' using errcode='ZX001';exception when insufficient_privilege then null;end;
 if loxada_submission.storage_access(w::text||'/'||cv::text,false) then raise exception 'Reader asset allowed';end if;execute 'reset role';
end $$;
select 'original_work' as suite,'passed' as result;
rollback;