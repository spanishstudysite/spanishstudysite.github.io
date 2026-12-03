-- Lets a teacher delete their own account from the menu (⚙️ Menu → Account → Delete my account).
-- The teacher must type their password again. This deletes the teacher account, their classes and
-- assignments, their library of units and sets, their share codes, and the animal student accounts
-- that were only in their classes (the same rule as deleting a class).
-- Run once in the Supabase SQL Editor. Safe to run again.

create or replace function teacher_delete_account(pw text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare t int;
begin
  t := (_tctx(pw))[1];
  -- animal student accounts that were only in this teacher's classes
  delete from students s where s.role = 'student'
    and s.id in (select m.student_id from class_members m join classes c on c.id = m.class_id where c.owner_id = t)
    and not exists (select 1 from class_members m join classes c on c.id = m.class_id
                    where m.student_id = s.id and c.owner_id <> t);
  -- keep other results from pointing at assignments that are about to go
  update results set assignment_id = null where assignment_id in (select id from assignments where owner_id = t);
  -- the account itself; classes, assignments, library, shares and members go with it (on delete cascade)
  delete from students where id = t and role = 'teacher';
end $$;
revoke all on function teacher_delete_account(text) from public;
grant execute on function teacher_delete_account(text) to anon;
