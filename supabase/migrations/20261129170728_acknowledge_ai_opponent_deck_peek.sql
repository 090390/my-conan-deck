create or replace function public.acknowledge_ai_opponent_deck_peek_v1(
  p_room_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth'
as $function$
declare
  v_user uuid := auth.uid();
  v_ai_user_id uuid;
begin
  if v_user is null then
    raise exception '로그인이 필요합니다.';
  end if;

  select b.ai_user_id
    into v_ai_user_id
  from public.private_ai_battles b
  where b.room_id = p_room_id
    and b.human_user_id = v_user;

  if v_ai_user_id is null then
    raise exception '본인이 진행 중인 AI 대전을 찾을 수 없습니다.';
  end if;

  update public.room_deck_peeks p
  set shared_acknowledged = true,
      updated_at = now()
  where p.room_id = p_room_id
    and p.viewer_user_id = v_user
    and p.source_user_id = v_ai_user_id
    and p.returned_at is null
    and jsonb_array_length(coalesce(p.cards, '[]'::jsonb)) > 0
    and jsonb_array_length(coalesce(p.shared_instance_ids, '[]'::jsonb))
        = jsonb_array_length(coalesce(p.cards, '[]'::jsonb));

  if not found then
    raise exception 'AI 대전에서 공개 확인할 상대 덱 살펴보기를 찾지 못했습니다.';
  end if;

  update public.room_match_states m
  set state_version = m.state_version + 1,
      last_action_label = 'AI 탐정이 상대 덱의 공개 열람 내용을 확인했습니다.'
  where m.room_id = p_room_id;

  return public.get_private_turn_state_v2(p_room_id);
end;
$function$;

revoke all on function public.acknowledge_ai_opponent_deck_peek_v1(uuid) from public;
revoke all on function public.acknowledge_ai_opponent_deck_peek_v1(uuid) from anon;
grant execute on function public.acknowledge_ai_opponent_deck_peek_v1(uuid) to authenticated;
