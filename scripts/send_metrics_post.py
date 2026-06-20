#!/usr/bin/env python3
import requests
payload=[{"event_type":"api_test_batch","session_id":"smoke_batch","value":1},{"event_type":"api_test_batch","session_id":"smoke_batch","value":2}]
url='http://127.0.0.1:8000/metrics/events'
try:
    r=requests.post(url,json=payload,timeout=5)
    print(r.status_code)
    print(r.text)
except Exception as e:
    print('ERR',e)
