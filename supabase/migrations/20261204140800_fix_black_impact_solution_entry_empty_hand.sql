-- If the player's hand is empty when Black Impact! becomes the solution,
-- skip the impossible mandatory hand selection instead of leaving an effect run
-- waiting for a card that does not exist.

UPDATE public.private_card_effect_catalog_v1 c
SET definitions = (
  SELECT jsonb_agg(
    CASE WHEN d.value->>'effectId'='card-0722-black-impact-solution-enter-discard-hand'
      THEN jsonb_set(
        d.value,
        '{steps,0,when}',
        '{"fact":"player.hand.count","value":0,"operator":"greater_than"}'::jsonb,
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
    SELECT 1 FROM jsonb_array_elements(c.definitions) d
    WHERE d->>'effectId'='card-0722-black-impact-solution-enter-discard-hand'
  );
