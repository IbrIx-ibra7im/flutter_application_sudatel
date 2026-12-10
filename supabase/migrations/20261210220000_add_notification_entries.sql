alter table public.announcements
  add column if not exists notifications jsonb not null default '[]'::jsonb;

alter table public.announcements
  add column if not exists show_dialog boolean not null default false;

insert into public.announcements (
  message_id,
  show_announcement,
  title,
  body,
  close_text,
  show_dialog,
  notifications
)
values (
  1,
  true,
  'إشعارات التطبيق',
  '',
  'إغلاق',
  false,
  '[{"id":"announcement-1","title":"🚀 تحديث جديد","body":"تمت إضافة مميزات جديدة وتحسين أداء التطبيق. اكتشف المميزات الجديدة واستمتع بتجربة أفضل!"}]'::jsonb
)
on conflict (message_id) do nothing;
