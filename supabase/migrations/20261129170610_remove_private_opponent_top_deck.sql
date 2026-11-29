create or replace function public.remove_private_opponent_top_deck_v1(
  p_room_id uuid,
  p_count integer
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth'
as $function$
declare
  v_user uuid := auth.uid();
  v_opponent_id uuid;
  v_match public.room_match_states%rowtype;
  v_deck jsonb;
  v_cards jsonb;
  v_pending jsonb;
  v_count integer := coalesce(p_count, 1);
begin
  if v_user is null then
    raise exception '로그인이 필요합니다.';
  end if;

  if not exists (
    select 1
    from public.room_players rp
    where rp.room_id = p_room_id
      and rp.user_id = v_user
  ) then
    raise exception '이 방의 참가자가 아닙니다.';
  end if;

  select *
    into v_match
  from public.room_match_states m
  where m.room_id = p_room_id
  for update;

  if not found or v_match.phase <> 'playing' or v_match.game_over then
    raise exception '진행 중인 게임에서만 상대 덱을 리무브할 수 있습니다.';
  end if;

  if v_match.pending_action is not null then
    raise exception '진행 중인 응답이나 공개 확인을 먼저 완료해 주세요.';
  end if;

  if exists (
    select 1
    from public.room_deck_peeks p
    where p.room_id = p_room_id
  ) then
    raise exception '현재 덱을 살펴보는 중입니다. 먼저 되돌려 주세요.';
  end if;

  select rp.user_id
    into v_opponent_id
  from public.room_players rp
  where rp.room_id = p_room_id
    and rp.user_id <> v_user
  order by rp.seat
  limit 1;

  if v_opponent_id is null then
    raise exception '상대 플레이어를 찾을 수 없습니다.';
  end if;

  select gs.deck_order
    into v_deck
  from public.room_player_game_states gs
  where gs.room_id = p_room_id
    and gs.user_id = v_opponent_id
  for update;

  if not found then
    raise exception '상대 덱 정보를 찾을 수 없습니다.';
  end if;

  if v_count < 1
     or v_count > jsonb_array_length(coalesce(v_deck, '[]'::jsonb)) then
    raise exception '리무브할 장수가 상대 덱의 카드 수를 벗어났습니다.';
  end if;

  select coalesce(
    jsonb_agg(e.value order by e.ordinality)
      filter (where e.ordinality <= v_count),
    '[]'::jsonb
  )
    into v_cards
  from jsonb_array_elements(coalesce(v_deck, '[]'::jsonb))
       with ordinality e(value, ordinality);

  if jsonb_array_length(coalesce(v_cards, '[]'::jsonb)) <> v_count then
    raise exception '상대 덱 위 카드 목록을 준비하지 못했습니다.';
  end if;

  v_pending := jsonb_build_object(
    'type', 'deck_remove_reveal',
    'source_user_id', v_opponent_id::text,
    'cards', v_cards,
    'acknowledged_user_ids', '[]'::jsonb,
    'requested_count', v_count
  );

  update public.room_match_states m
  set pending_action = v_pending,
      state_version = m.state_version + 1,
      last_action_label = format(
        '상대 덱 위 %s장을 양쪽 플레이어에게 공개했습니다. 두 사람 모두 확인하면 리무브로 이동합니다.',
        v_count
      )
  where m.room_id = p_room_id;

  return public.get_private_turn_state_v2(p_room_id);
end;
$function$;

revoke all on function public.remove_private_opponent_top_deck_v1(uuid, integer) from public;
revoke all on function public.remove_private_opponent_top_deck_v1(uuid, integer) from anon;
grant execute on function public.remove_private_opponent_top_deck_v1(uuid, integer) to authenticated;
