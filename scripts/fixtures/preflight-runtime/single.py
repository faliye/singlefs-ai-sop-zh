#!/usr/bin/env python3
# 样本：同一时刻只许一个实例。设了 SAMPLE_STOP_FILE 就一直跑到那个文件出现。
# admission: always 样本：每次调都有意义
# run-condition: single-instance
import os
import sys
import time
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from preflight import preflight  # noqa: E402

if __name__ == '__main__':
    preflight(__file__)
    print('起来了', flush=True)
    stop_file = os.environ.get('SAMPLE_STOP_FILE')
    if stop_file:
        for _ in range(300):
            if os.path.isfile(stop_file):
                break
            time.sleep(0.1)
