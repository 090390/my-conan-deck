-- A temporary draw-on-removal keyword granted by Jin & Vermouth also
-- applies when ordinary contact (rather than a DSL effect) removes the
-- character from the field.

DO $patch$
DECLARE
  v_def text;
  v_anchor text;
  v_replacement text;
BEGIN
  v_def := pg_get_functiondef('public.resolve_private_character_contact(uuid,jsonb)'::regprocedure);
  v_anchor := $anchor$      UPDATE public.room_player_turn_boards b
      SET field_cards = v_target_field_new,
          remove_count = coalesce(b.remove_count, 0) + 1,
          updated_at = now()
      WHERE b.room_id = p_room_id AND b.user_id = v_target_user;
      v_label := format('컨택 성공: 공격자가 AP %s 대 %s로 승리했습니다. 대상 카드는 리무브되었고, 공격자는 슬립 상태가 되었습니다.', v_attacker_ap, v_target_ap);$anchor$;
  v_replacement := $replace$      UPDATE public.room_player_turn_boards b
      SET field_cards = v_target_field_new,
          remove_count = coalesce(b.remove_count, 0) + 1,
          updated_at = now()
      WHERE b.room_id = p_room_id AND b.user_id = v_target_user;

      IF EXISTS (
        SELECT 1
          FROM jsonb_array_elements(coalesce(v_target_card->'dsl_keywords','[]'::jsonb)) k(value)
         WHERE k.value->>'keyword'='draw_on_field_removed'
           AND coalesce(nullif(k.value->>'expires_turn_number','')::integer,2147483647)
               >= (SELECT turn_number FROM public.room_match_states WHERE room_id=p_room_id)
      ) THEN
        PERFORM public.draw_private_turn_card(p_room_id,v_target_user,'hand');
      END IF;

      v_label := format('컨택 성공: 공격자가 AP %s 대 %s로 승리했습니다. 대상 카드는 리무브되었고, 공격자는 슬립 상태가 되었습니다.', v_attacker_ap, v_target_ap);$replace$;
  IF strpos(v_def,'draw_on_field_removed')=0 THEN
    IF strpos(v_def,v_anchor)=0 THEN
      RAISE EXCEPTION 'Contact-removal granted-keyword insertion anchor not found';
    END IF;
    EXECUTE replace(v_def,v_anchor,v_replacement);
  END IF;
END
$patch$;
