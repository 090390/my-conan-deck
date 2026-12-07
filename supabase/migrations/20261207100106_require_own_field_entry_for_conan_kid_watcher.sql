BEGIN;

UPDATE public.private_card_effect_catalog_v1 c
SET definitions = (
  SELECT jsonb_agg(
    CASE
      WHEN d.value->>'effectId' = 'card-1170-on-enter-level5-blue-white-remove-ap8000'
       AND NOT EXISTS (
         SELECT 1
         FROM jsonb_array_elements(coalesce(d.value->'conditions','[]'::jsonb)) existing(value)
         WHERE existing.value->>'fact'='entry.controller_is_source_controller'
           AND existing.value->>'operator'='equals'
           AND existing.value->'value'='true'::jsonb
       )
      THEN jsonb_set(
        d.value,
        '{conditions}',
        coalesce(d.value->'conditions','[]'::jsonb)
          || jsonb_build_array(jsonb_build_object(
            'fact','entry.controller_is_source_controller',
            'value',true,
            'operator','equals'
          )),
        true
      )
      ELSE d.value
    END
    ORDER BY d.ordinality
  )
  FROM jsonb_array_elements(c.definitions) WITH ORDINALITY d(value, ordinality)
),
updated_at=now()
WHERE c.catalog_id='main'
  AND EXISTS (
    SELECT 1
    FROM jsonb_array_elements(c.definitions) d(value)
    WHERE d.value->>'effectId'='card-1170-on-enter-level5-blue-white-remove-ap8000'
  );

COMMIT;
