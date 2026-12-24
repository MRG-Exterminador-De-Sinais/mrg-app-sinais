-- Retry only the existing Community web-push queue; push_acordar returns without HTTP when no eligible pending notification exists.
-- No other job, permission, page, message or membership is modified.
select cron.schedule('mrg-community-push-retry-v3','* * * * *','select mrg_comunidade_priv.push_acordar();');
-- Rollback only this job: select cron.unschedule('mrg-community-push-retry-v3');
