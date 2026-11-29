
alter table public.room_deck_peeks
  add column if not exists return_order_requested boolean not null default false,
  add column if not exists return_order_destination text;


create or replace function public.request_private_deck_peek_return_order_v1(
  p_room_id uuid,
  p_destination text
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth'
as $function$
declare
  v_user uuid := auth.uid();
  v_destination text := lower(coalesce(p_destination, 'top'));
  v_peek public.room_deck_peeks%rowtype;
  v_deck jsonb;
  v_is_ai_owner boolean := false;
begin
  if v_user is null then
    raise exception '로그인이 필요합니다.';
  end if;

  if v_destination not in ('top', 'bottom') then
    raise exception '덱 되돌리기 위치는 top 또는 bottom이어야 합니다.';
  end if;

  if not exists (
    select 1 from public.room_players rp
    where rp.room_id = p_room_id and rp.user_id = v_user
  ) then
    raise exception '이 방의 참가자가 아닙니다.';
  end if;

  perform 1
  from public.room_match_states m
  where m.room_id = p_room_id
    and m.phase = 'playing'
    and not m.game_over
    and m.pending_action is null
  for update;

  if not found then
    raise exception '진행 중인 응답이 없고 게임이 진행 중일 때만 순서 지정을 요청할 수 있습니다.';
  end if;

  select *
    into v_peek
  from public.room_deck_peeks p
  where p.room_id = p_room_id
    and p.viewer_user_id = v_user
    and p.source_user_id <> v_user
    and p.returned_at is null
  for update;

  if not found then
    raise exception '상대 덱에서 살펴본 카드가 없습니다.';
  end if;

  if coalesce(v_peek.shared_acknowledged, false) is not true
     or jsonb_array_length(coalesce(v_peek.cards, '[]'::jsonb)) = 0
     or jsonb_array_length(coalesce(v_peek.shared_instance_ids, '[]'::jsonb))
        <> jsonb_array_length(coalesce(v_peek.cards, '[]'::jsonb)) then
    raise exception '상대가 공개된 카드를 모두 확인한 뒤에 순서 지정을 요청할 수 있습니다.';
  end if;

  if coalesce(v_peek.return_order_requested, false) then
    raise exception '이미 상대 덱 소유자가 카드 순서를 정하고 있습니다.';
  end if;

  select exists (
    select 1
    from public.private_ai_battles b
    where b.room_id = p_room_id
      and b.human_user_id = v_user
      and b.ai_user_id = v_peek.source_user_id
  ) into v_is_ai_owner;

  if v_is_ai_owner then
    select gs.deck_order
      into v_deck
    from public.room_player_game_states gs
    where gs.room_id = p_room_id
      and gs.user_id = v_peek.source_user_id
    for update;

    if not found then
      raise exception 'AI 탐정의 덱 정보를 찾을 수 없습니다.';
    end if;

    if v_destination = 'top' then
      v_deck := coalesce(v_peek.cards, '[]'::jsonb) || coalesce(v_deck, '[]'::jsonb);
    else
      v_deck := coalesce(v_deck, '[]'::jsonb) || coalesce(v_peek.cards, '[]'::jsonb);
    end if;

    update public.room_player_game_states gs
      set deck_order = v_deck,
          updated_at = now()
    where gs.room_id = p_room_id
      and gs.user_id = v_peek.source_user_id;

    delete from public.room_deck_peeks p
    where p.room_id = p_room_id
      and p.viewer_user_id = v_user
      and p.source_user_id = v_peek.source_user_id;

    update public.room_match_states m
      set state_version = m.state_version + 1,
          last_action_label = format(
            'AI 탐정이 살펴본 카드의 기존 순서를 유지해 상대 덱 %s에 되돌렸습니다.',
            case when v_destination = 'top' then '위' else '아래' end
          )
    where m.room_id = p_room_id;
  else
    update public.room_deck_peeks p
      set return_order_requested = true,
          return_order_destination = v_destination,
          updated_at = now()
    where p.room_id = p_room_id
      and p.viewer_user_id = v_user
      and p.source_user_id = v_peek.source_user_id
      and p.returned_at is null;

    update public.room_match_states m
      set state_version = m.state_version + 1,
          last_action_label = format(
            '상대 덱 소유자에게 살펴본 %s장의 순서 지정을 요청했습니다. 덱 소유자가 정한 순서대로 덱 %s에 되돌립니다.',
            jsonb_array_length(coalesce(v_peek.cards, '[]'::jsonb)),
            case when v_destination = 'top' then '위' else '아래' end
          )
    where m.room_id = p_room_id;
  end if;

  return public.get_private_turn_state_v2(p_room_id);
end;
$function$;

revoke all on function public.request_private_deck_peek_return_order_v1(uuid, text) from public;
revoke all on function public.request_private_deck_peek_return_order_v1(uuid, text) from anon;
grant execute on function public.request_private_deck_peek_return_order_v1(uuid, text) to authenticated;



create or replace function public.complete_private_deck_peek_return_order_v1(
  p_room_id uuid,
  p_instance_order jsonb
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth'
as $function$
declare
  v_user uuid := auth.uid();
  v_peek public.room_deck_peeks%rowtype;
  v_deck jsonb;
  v_ordered_cards jsonb;
  v_card_count integer;
  v_destination text;
begin
  if v_user is null then
    raise exception '로그인이 필요합니다.';
  end if;

  if not exists (
    select 1 from public.room_players rp
    where rp.room_id = p_room_id and rp.user_id = v_user
  ) then
    raise exception '이 방의 참가자가 아닙니다.';
  end if;

  perform 1
  from public.room_match_states m
  where m.room_id = p_room_id
    and m.phase = 'playing'
    and not m.game_over
    and m.pending_action is null
  for update;

  if not found then
    raise exception '진행 중인 응답이 없고 게임이 진행 중일 때만 덱 순서를 확정할 수 있습니다.';
  end if;

  select *
    into v_peek
  from public.room_deck_peeks p
  where p.room_id = p_room_id
    and p.source_user_id = v_user
    and p.viewer_user_id <> v_user
    and p.returned_at is null
    and coalesce(p.return_order_requested, false)
  for update;

  if not found then
    raise exception '내 덱의 카드 순서 지정 요청이 없습니다.';
  end if;

  if coalesce(v_peek.shared_acknowledged, false) is not true then
    raise exception '살펴본 카드의 공개 확인을 먼저 완료해야 합니다.';
  end if;

  if jsonb_typeof(p_instance_order) is distinct from 'array'
     or jsonb_array_length(coalesce(p_instance_order, '[]'::jsonb))
        <> jsonb_array_length(coalesce(v_peek.cards, '[]'::jsonb)) then
    raise exception '되돌릴 카드의 순서 목록이 올바르지 않습니다.';
  end if;

  if (
    select count(distinct item.value)
    from jsonb_array_elements_text(p_instance_order) item(value)
  ) <> jsonb_array_length(p_instance_order) then
    raise exception '카드 순서에 중복된 카드가 있습니다.';
  end if;

  select coalesce(jsonb_agg(card.value order by ids.ordinality), '[]'::jsonb)
    into v_ordered_cards
  from jsonb_array_elements_text(p_instance_order) with ordinality ids(value, ordinality)
  join jsonb_array_elements(coalesce(v_peek.cards, '[]'::jsonb)) card(value)
    on card.value ->> 'instance_id' = ids.value;

  v_card_count := jsonb_array_length(coalesce(v_peek.cards, '[]'::jsonb));
  if jsonb_array_length(coalesce(v_ordered_cards, '[]'::jsonb)) <> v_card_count then
    raise exception '순서 목록에 현재 살펴본 카드가 모두 포함되어 있지 않습니다.';
  end if;

  v_destination := lower(coalesce(v_peek.return_order_destination, 'top'));
  if v_destination not in ('top', 'bottom') then
    raise exception '요청된 덱 되돌리기 위치가 올바르지 않습니다.';
  end if;

  select gs.deck_order
    into v_deck
  from public.room_player_game_states gs
  where gs.room_id = p_room_id
    and gs.user_id = v_user
  for update;

  if not found then
    raise exception '내 덱 정보를 찾을 수 없습니다.';
  end if;

  if v_destination = 'top' then
    v_deck := coalesce(v_ordered_cards, '[]'::jsonb) || coalesce(v_deck, '[]'::jsonb);
  else
    v_deck := coalesce(v_deck, '[]'::jsonb) || coalesce(v_ordered_cards, '[]'::jsonb);
  end if;

  update public.room_player_game_states gs
    set deck_order = v_deck,
        updated_at = now()
  where gs.room_id = p_room_id
    and gs.user_id = v_user;

  delete from public.room_deck_peeks p
  where p.room_id = p_room_id
    and p.viewer_user_id = v_peek.viewer_user_id
    and p.source_user_id = v_user;

  update public.room_match_states m
    set state_version = m.state_version + 1,
        last_action_label = format(
          '덱 소유자가 살펴본 %s장의 순서를 정해 덱 %s에 되돌렸습니다.',
          v_card_count,
          case when v_destination = 'top' then '위' else '아래' end
        )
  where m.room_id = p_room_id;

  return public.get_private_turn_state_v2(p_room_id);
end;
$function$;

revoke all on function public.complete_private_deck_peek_return_order_v1(uuid, jsonb) from public;
revoke all on function public.complete_private_deck_peek_return_order_v1(uuid, jsonb) from anon;
grant execute on function public.complete_private_deck_peek_return_order_v1(uuid, jsonb) to authenticated;


CREATE OR REPLACE FUNCTION public.get_private_turn_state_v2(p_room_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_user uuid := auth.uid();
  v_result jsonb;
  v_my_remove jsonb;
  v_opponent_remove jsonb;
  v_boards jsonb;
  v_my_peek jsonb;
  v_opponent_peek_order_request jsonb;
  v_shared_peeks jsonb;
  v_shared_hand_reveal jsonb;
  v_my_deck_count integer := 0;
  v_my_file_cards jsonb := '[]'::jsonb;
  v_winner_name text;
  v_winner_turn integer;
begin
  if v_user is null then raise exception '로그인이 필요합니다.'; end if;
  if not exists (select 1 from public.room_players rp where rp.room_id = p_room_id and rp.user_id = v_user) then
    raise exception '이 방의 참가자가 아닙니다.';
  end if;
  v_result := public.get_private_turn_state(p_room_id);
  select coalesce(m.end_display_names ->> (v_result ->> 'winner_user_id'), (select coalesce(nullif(rp.temporary_nickname,''), '플레이어 ' || rp.seat::text) from public.room_players rp where rp.room_id=p_room_id and rp.user_id=(v_result ->> 'winner_user_id')::uuid)), coalesce(m.winner_turn_number, (v_result ->> 'turn_number')::integer)
    into v_winner_name, v_winner_turn from public.room_match_states m where m.room_id=p_room_id;

  select coalesce(gs.remove_cards, '[]'::jsonb) into v_my_remove
  from public.room_player_game_states gs where gs.room_id = p_room_id and gs.user_id = v_user;
  select coalesce(gs.file_cards, '[]'::jsonb) into v_my_file_cards
  from public.room_player_game_states gs where gs.room_id = p_room_id and gs.user_id = v_user;
  select coalesce(gs.remove_cards, '[]'::jsonb) into v_opponent_remove
  from public.room_player_game_states gs where gs.room_id = p_room_id and gs.user_id <> v_user order by gs.seat limit 1;

  select jsonb_build_object(
    'source_user_id', p.source_user_id,
    'source_display_name', coalesce(nullif(rp.temporary_nickname, ''), '플레이어 ' || rp.seat::text),
    'cards', p.cards,
    'shared_instance_ids', coalesce(p.shared_instance_ids, '[]'::jsonb),
    'shared_acknowledged', coalesce(p.shared_acknowledged, false),
    'return_order_requested', coalesce(p.return_order_requested, false),
    'return_order_destination', p.return_order_destination
  ) into v_my_peek
  from public.room_deck_peeks p
  join public.room_players rp on rp.room_id = p.room_id and rp.user_id = p.source_user_id
  where p.room_id = p_room_id and p.viewer_user_id = v_user and p.returned_at is null;

  select coalesce(jsonb_agg(jsonb_build_object(
    'source_user_id', p.source_user_id,
    'source_display_name', coalesce(nullif(rp.temporary_nickname, ''), '플레이어 ' || rp.seat::text),
    'card', card.value,
    'returned', (p.returned_at is not null)
  ) order by card.ordinality), '[]'::jsonb) into v_shared_peeks
  from public.room_deck_peeks p
  join public.room_players rp on rp.room_id = p.room_id and rp.user_id = p.source_user_id
  cross join lateral jsonb_array_elements(coalesce(p.cards, '[]'::jsonb)) with ordinality card(value, ordinality)
  where p.room_id = p_room_id and p.viewer_user_id <> v_user
    and not coalesce(p.shared_acknowledged, false)
    and coalesce(p.shared_instance_ids, '[]'::jsonb) @> jsonb_build_array(card.value ->> 'instance_id');

  select jsonb_build_object(
    'requester_user_id', p.viewer_user_id,
    'requester_display_name', coalesce(nullif(viewer_rp.temporary_nickname, ''), '플레이어 ' || viewer_rp.seat::text),
    'cards', p.cards,
    'destination', p.return_order_destination
  ) into v_opponent_peek_order_request
  from public.room_deck_peeks p
  join public.room_players viewer_rp
    on viewer_rp.room_id = p.room_id and viewer_rp.user_id = p.viewer_user_id
  where p.room_id = p_room_id
    and p.source_user_id = v_user
    and p.viewer_user_id <> v_user
    and p.returned_at is null
    and coalesce(p.return_order_requested, false);

  select jsonb_build_object(
    'source_user_id', r.source_user_id,
    'source_display_name', coalesce(nullif(rp.temporary_nickname, ''), '플레이어 ' || rp.seat::text),
    'cards', r.cards
  ) into v_shared_hand_reveal
  from public.room_hand_reveals r
  join public.room_players rp on rp.room_id=r.room_id and rp.user_id=r.source_user_id
  where r.room_id=p_room_id and r.viewer_user_id=v_user;

  select jsonb_array_length(coalesce(gs.deck_order, '[]'::jsonb))
    + coalesce((select jsonb_array_length(p.cards) from public.room_deck_peeks p where p.room_id=p_room_id and p.source_user_id=v_user and p.returned_at is null),0)
  into v_my_deck_count
  from public.room_player_game_states gs where gs.room_id=p_room_id and gs.user_id=v_user;

  select coalesce(jsonb_agg(
    b.value || jsonb_build_object(
      'temporary_nickname', rp.temporary_nickname,
      'display_name', coalesce(nullif(rp.temporary_nickname, ''), '플레이어 ' || rp.seat::text),
      'case_phase', coalesce(tb.case_phase, 'incident'),
      'next_hint_pending', coalesce(tb.next_hint_pending, false),
      'base_action_done', coalesce(tb.base_action_done, false),
      'base_card_played_this_turn', coalesce(tb.base_card_played_this_turn, false),
      'character_played_this_turn', coalesce(tb.character_played_this_turn, false),
      'base_character_played_this_turn', coalesce(tb.base_character_played_this_turn, false),
      'partner_mr_card', tb.partner_mr_card,
      'partner_non_mr_cards', coalesce(tb.partner_non_mr_cards, '[]'::jsonb),
      'evidence_private_cards', case when rp.user_id = v_user then coalesce((
        select jsonb_agg(
          case
            when coalesce((ev.value ->> 'face_up')::boolean,false) is true then ev.value
            else jsonb_build_object('instance_id', ev.value ->> 'instance_id', 'face_up', false)
          end order by ev.ordinality
        )
        from public.room_player_game_states evidence_state
        cross join lateral jsonb_array_elements(coalesce(evidence_state.evidence_cards, '[]'::jsonb)) with ordinality ev(value, ordinality)
        where evidence_state.room_id = p_room_id and evidence_state.user_id = rp.user_id
      ), '[]'::jsonb) else '[]'::jsonb end,
      'evidence_public_cards', coalesce((
        select jsonb_agg(
          case
            when coalesce((ev.value ->> 'face_up')::boolean,false) is true then ev.value
            else jsonb_build_object('instance_id', ev.value ->> 'instance_id', 'face_up', false)
          end order by ev.ordinality
        )
        from public.room_player_game_states gs
        cross join lateral jsonb_array_elements(coalesce(gs.evidence_cards, '[]'::jsonb)) with ordinality ev(value, ordinality)
        where gs.room_id=p_room_id and gs.user_id=rp.user_id and coalesce(ev.value ->> 'face_up','false')='true'
      ), '[]'::jsonb),
      'deck_count', coalesce((
        select jsonb_array_length(coalesce(gs.deck_order, '[]'::jsonb))
          + coalesce((select jsonb_array_length(p.cards) from public.room_deck_peeks p where p.room_id=p_room_id and p.source_user_id=rp.user_id and p.returned_at is null),0)
        from public.room_player_game_states gs where gs.room_id=p_room_id and gs.user_id=rp.user_id
      ),0)
    ) order by rp.seat
  ), '[]'::jsonb) into v_boards
  from jsonb_array_elements(coalesce(v_result -> 'boards', '[]'::jsonb)) b(value)
  join public.room_players rp on rp.room_id=p_room_id and rp.user_id::text=(b.value ->> 'user_id')
  left join public.room_player_turn_boards tb on tb.room_id=p_room_id and tb.user_id=rp.user_id;

  return v_result || jsonb_build_object(
    'case_phase', coalesce((select tb.case_phase from public.room_player_turn_boards tb where tb.room_id=p_room_id and tb.user_id=v_user), 'incident'),
    'winner_display_name', v_winner_name,
    'winner_turn_number', v_winner_turn,
    'my_remove_cards', coalesce(v_my_remove, '[]'::jsonb),
    'my_file_cards', coalesce(v_my_file_cards, '[]'::jsonb),
    'opponent_remove_cards', coalesce(v_opponent_remove, '[]'::jsonb),
    'boards', coalesce(v_boards, '[]'::jsonb),
    'my_deck_count', coalesce(v_my_deck_count, 0),
    'my_deck_peek', v_my_peek,
    'opponent_deck_peek_order_request', v_opponent_peek_order_request,
    'shared_deck_peek_cards', coalesce(v_shared_peeks, '[]'::jsonb),
    'shared_hand_reveal', v_shared_hand_reveal,
    'deck_peek_in_progress', exists (select 1 from public.room_deck_peeks p where p.room_id=p_room_id and p.returned_at is null),
    'deck_peek_waiting_for_ack', exists (select 1 from public.room_deck_peeks p where p.room_id=p_room_id and p.returned_at is not null and not coalesce(p.shared_acknowledged,false) and jsonb_array_length(coalesce(p.shared_instance_ids,'[]'::jsonb)) > 0),
    'deck_peek_locked', exists (select 1 from public.room_deck_peeks p where p.room_id=p_room_id),
    'is_first_player', ((v_result ->> 'first_player_user_id') = v_user::text),
    'my_role', case when (v_result ->> 'first_player_user_id') = v_user::text then 'first' else 'second' end,
    'cancel_requested_by', to_jsonb(coalesce((select m.cancel_requested_by from public.room_match_states m where m.room_id = p_room_id), '{}'::uuid[])),
    'cancel_vote_count', cardinality(coalesce((select m.cancel_requested_by from public.room_match_states m where m.room_id = p_room_id), '{}'::uuid[])),
    'cancelled', coalesce((select m.game_over and m.winner_user_id is null and m.last_action_label like '모의전 취소 완료:%' from public.room_match_states m where m.room_id = p_room_id), false)
  );
end;
$function$
;
