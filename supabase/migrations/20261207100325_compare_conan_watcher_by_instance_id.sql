BEGIN;

UPDATE public.private_card_effect_catalog_v1 c
SET definitions = (
  SELECT jsonb_agg(
    CASE
      WHEN d.value->>'effectId'='card-1170-on-enter-level5-blue-white-remove-ap8000'
      THEN jsonb_set(
        d.value,
        '{conditions}',
        (
          SELECT jsonb_agg(
            CASE
              WHEN condition.value->>'fact'='entry.source.card_id'
               AND condition.value->>'operator'='not_equals'
              THEN jsonb_build_object(
                'fact','entry.source.instance_id',
                'value',jsonb_build_object('fact','source.instance_id'),
                'operator','not_equals'
              )
              ELSE condition.value
            END
            ORDER BY condition.ordinality
          )
          FROM jsonb_array_elements(coalesce(d.value->'conditions','[]'::jsonb))
            WITH ORDINALITY condition(value,ordinality)
        ),
        true
      )
      ELSE d.value
    END
    ORDER BY d.ordinality
  )
  FROM jsonb_array_elements(c.definitions) WITH ORDINALITY d(value,ordinality)
),
updated_at=now()
WHERE c.catalog_id='main'
  AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(c.definitions) d(value)
    WHERE d.value->>'effectId'='card-1170-on-enter-level5-blue-white-remove-ap8000'
  );

COMMIT;
