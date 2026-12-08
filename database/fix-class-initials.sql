-- Fix: class initials + period won't save or show ("Add initials + period" never goes away).
-- Cause: an older setup script (classes.sql, sharing.sql or libraries.sql) was run again after
-- animal-logins.sql, and it replaced teacher_class with a version that has no 'tag' / 'tags' steps,
-- so saving initials quietly did nothing.
-- This puts back the full teacher_class: create, delete, remove, initials (tag, tags) and library sharing
-- (share, unshare, leave). It changes no data. Safe to run again any time.
-- Paste the whole file into the Supabase SQL Editor and press Run.

alter table classes add column if not exists tag text;
create unique index if not exists classes_tag_key on classes (lower(tag)) where tag is not null;

create or replace function teacher_class(pw text, act text, nm text, cid int, sid int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c int[]; k text; r int; i int;
begin
  c := _tctx(pw);
  if act = 'create' then
    nm := trim(nm);
    if length(nm) < 1 or length(nm) > 60 then raise exception 'bad name'; end if;
    loop
      k := '';
      for i in 1..6 loop k := k || substr('ABCDEFGHJKMNPQRSTUVWXYZ23456789', 1 + floor(random() * 31)::int, 1); end loop;
      exit when not exists (select 1 from classes where code = k);
    end loop;
    insert into classes (name, code, owner_id) values (nm, k, c[2]) returning id into r;
    return jsonb_build_object('id', r, 'code', k);
  elsif act = 'delete' then
    -- animal usernames only make sense in their class, so those student accounts go with it
    delete from students s where s.role = 'student'
      and s.id in (select student_id from class_members where class_id = (select id from classes where id = cid and owner_id = c[2]))
      and not exists (select 1 from class_members m where m.student_id = s.id and m.class_id <> cid);
    delete from classes where id = cid and owner_id = c[2];
  elsif act = 'remove' then
    delete from class_members where student_id = sid
      and class_id = (select id from classes where id = cid and owner_id = c[2]);
  elsif act = 'tag' then
    k := lower(regexp_replace(coalesce(nm, ''), '[^A-Za-z0-9]', '', 'g'));
    if k !~ '^[a-z]{2,3}[0-9]{1,2}$' then raise exception 'bad tag'; end if;
    if not exists (select 1 from classes where id = cid and owner_id = c[2]) then raise exception 'bad class'; end if;
    if exists (select 1 from classes where lower(tag) = k and id <> cid) then raise exception 'tag taken'; end if;
    if exists (select 1 from class_members cm join students s on s.id = cm.student_id
               where cm.class_id = cid and s.role = 'student' and s.name ~ '^[a-z]+[a-z]{2,3}[0-9]{1,2}$')
       and (select tag from classes where id = cid) is distinct from k then raise exception 'tag locked'; end if;
    update classes set tag = k where id = cid;
    return to_jsonb(k);
  elsif act = 'tags' then
    return coalesce((select jsonb_object_agg(id::text, tag) from classes where owner_id = c[2] and tag is not null), '{}'::jsonb);
  elsif act = 'share' then
    if c[1] <> c[2] then raise exception 'not owner'; end if;
    select id into r from students where lower(name) = lower(trim(nm)) and role = 'teacher';
    if r is null then raise exception 'no teacher'; end if;
    if r = c[1] then raise exception 'is you'; end if;
    insert into lib_members (owner_id, teacher_id) values (c[1], r) on conflict do nothing;
  elsif act = 'unshare' then
    if c[1] <> c[2] then raise exception 'not owner'; end if;
    delete from lib_members where owner_id = c[1] and teacher_id = sid;
  elsif act = 'leave' then
    delete from lib_members where owner_id = c[2] and teacher_id = c[1];
  end if;
  return null;
end $$;
grant execute on function teacher_class(text, text, text, int, int) to anon;

-- Check: every class and its initials. A class with students but no tag still needs initials added on the site.
select id, name, tag from classes order by id;
