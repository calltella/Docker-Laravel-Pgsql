-- 呼び出し元が同じpsql接続内で一時対応表を作り、\copyでCSVを読み込む。

-- 数値 ID が偶然一致していても採用せず、必ず案件番号を経由する。
CREATE TEMP TABLE file_join_candidates AS
SELECT f.id AS file_id, f.join_id AS old_join_id, s.apid,
       count(t.id) AS match_count, min(t.id) AS new_join_id
FROM public.apline_file_store f
LEFT JOIN source_base_map s ON s.id = f.join_id
LEFT JOIN target_base_map t ON t.apid = s.apid AND btrim(s.apid) <> ''
WHERE f.join_id IS NOT NULL
GROUP BY f.id, f.join_id, s.apid;

-- 承認済みの未紐づけ9件だけをNULL化する。添付IDと旧関連IDの両方を照合する。
CREATE TEMP TABLE approved_unlinked_files (file_id bigint PRIMARY KEY, old_join_id bigint);
INSERT INTO approved_unlinked_files VALUES
    (3868,0),(3869,0),(3870,0),(3871,0),(3892,28772),
    (3893,0),(3894,28774),(3895,0),(3898,0);
UPDATE file_join_candidates c SET new_join_id = NULL
FROM approved_unlinked_files a
WHERE c.file_id = a.file_id AND c.old_join_id = a.old_join_id
  AND c.match_count = 0 AND c.apid IS NULL;

SELECT file_id, old_join_id, apid, match_count
FROM file_join_candidates WHERE match_count <> 1 ORDER BY file_id;
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM file_join_candidates c WHERE c.match_count <> 1
        AND NOT (c.match_count = 0 AND c.apid IS NULL AND EXISTS (
            SELECT 1 FROM approved_unlinked_files a
            WHERE a.file_id = c.file_id AND a.old_join_id = c.old_join_id
        ))
    ) THEN
        RAISE EXCEPTION '添付の案件番号対応が欠損または重複しています。DB更新・サービス停止前に中止します。';
    END IF;
END $$;

-- 監査CSVも呼び出し元の\copyで出力する（サーバー側COPYは使用しない）。
UPDATE public.apline_file_store f SET join_id = c.new_join_id
FROM file_join_candidates c WHERE f.id = c.file_id;
