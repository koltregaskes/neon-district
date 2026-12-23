"""Minimal BVH reader: joint world positions and rotations per frame (numpy)."""
import numpy as np


def _rot(axis, deg):
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    o, z = np.ones_like(a), np.zeros_like(a)
    if axis == "X":
        m = [[o, z, z], [z, c, -s], [z, s, c]]
    elif axis == "Y":
        m = [[c, z, s], [z, o, z], [-s, z, c]]
    else:
        m = [[c, -s, z], [s, c, z], [z, z, o]]
    return np.stack([np.stack(r, -1) for r in m], -2)


class Bvh:
    def __init__(self, path):
        toks = open(path, errors="replace").read().split()
        i = 0
        self.names, self.parent, self.offset, self.chan = [], [], [], []
        stack = []
        while toks[i] != "MOTION":
            t = toks[i]
            if t in ("ROOT", "JOINT"):
                self.names.append(toks[i + 1])
                self.parent.append(stack[-1] if stack else -1)
                self.offset.append(None)
                self.chan.append([])
                cur = len(self.names) - 1
                i += 2
            elif t == "End":
                self.names.append(self.names[stack[-1]] + "_end")
                self.parent.append(stack[-1])
                self.offset.append(None)
                self.chan.append([])
                cur = len(self.names) - 1
                i += 2
            elif t == "{":
                stack.append(cur)
                i += 1
            elif t == "}":
                stack.pop()
                i += 1
            elif t == "OFFSET":
                self.offset[stack[-1]] = [float(x) for x in toks[i + 1:i + 4]]
                i += 4
            elif t == "CHANNELS":
                n = int(toks[i + 1])
                self.chan[stack[-1]] = toks[i + 2:i + 2 + n]
                i += 2 + n
            else:
                i += 1
        i += 1
        assert toks[i] == "Frames:"
        nf = int(toks[i + 1])
        self.dt = float(toks[i + 4])
        nch = sum(len(c) for c in self.chan)
        data = np.array(toks[i + 5:i + 5 + nf * nch], dtype=float).reshape(nf, nch)
        self.nf = nf
        self.offset = np.array(self.offset)
        self.pos = np.zeros((nf, len(self.names), 3))
        self.rot = np.zeros((nf, len(self.names), 3, 3))
        c = 0
        for j, ch in enumerate(self.chan):
            R = np.broadcast_to(np.eye(3), (nf, 3, 3)).copy()
            T = np.broadcast_to(self.offset[j], (nf, 3)).copy()
            for k, name in enumerate(ch):
                v = data[:, c + k]
                if name.endswith("position"):
                    T[:, "XYZ".index(name[0])] = v
                else:
                    R = R @ _rot(name[0], v)
            c += len(ch)
            p = self.parent[j]
            if p < 0:
                self.rot[:, j] = R
                self.pos[:, j] = T
            else:
                self.rot[:, j] = self.rot[:, p] @ R
                self.pos[:, j] = self.pos[:, p] + np.einsum("fij,fj->fi", self.rot[:, p], T)

    def p(self, name):
        return self.pos[:, self.names.index(name)]

    def r(self, name):
        return self.rot[:, self.names.index(name)]
