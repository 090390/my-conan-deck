DO $migration$
DECLARE
  v_changed integer;
BEGIN
  UPDATE public.private_card_effect_catalog_v1 c
  SET definitions = (
    SELECT jsonb_agg(
      CASE
        WHEN e.value->>'effectId' = 'card-0704-hirameki-rest-character' THEN
          jsonb_set(
            e.value,
            '{trigger}',
            (e.value->'trigger') - 'scope',
            true
          )
        ELSE e.value
      END
      ORDER BY e.ordinality
    )
    FROM jsonb_array_elements(coalesce(c.definitions, '[]'::jsonb))
      WITH ORDINALITY e(value, ordinality)
  ),
  updated_at = now()
  WHERE c.catalog_id = 'main'
    AND EXISTS (
      SELECT 1
      FROM jsonb_array_elements(coalesce(c.definitions, '[]'::jsonb)) e(value)
      WHERE e.value->>'effectId' = 'card-0704-hirameki-rest-character'
    );

  GET DIAGNOSTICS v_changed = ROW_COUNT;
  IF v_changed <> 1 THEN
    RAISE EXCEPTION 'Expected to update exactly one main card-effect catalog row, changed %.', v_changed;
  END IF;
END
$migration$;
