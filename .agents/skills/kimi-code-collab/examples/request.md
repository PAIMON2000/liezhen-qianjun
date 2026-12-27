任务类型：独立审查。仅返回一条可复现反例和预期结果。不得修改文件。
输入：initial 是初始目标。events 是按顺序排列的 (accepted, target) 对。编号 0 有效。
要求：只在接受事件时更新目标。
候选实现：
    def choose(initial, events):
        current = initial
        for accepted, target in events:
            if accepted and target:
                current = target
        return current
