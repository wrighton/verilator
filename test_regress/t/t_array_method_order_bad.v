// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class C;
  int rank;
endclass

module t;
  typedef struct {int v;} st_t;
  C c[2];
  C cv[$];
  C cq[$];
  int u[2][2];
  int uv[$][2];
  st_t sd[];
  chandle ha[int];
  chandle hv[$];
  event ev[2];
  event evv[$];
  st_t sq[$];
  st_t sv[$];
  initial begin
    // Bad: keys without relational operators (IEEE 1800-2023 7.12.1, 7.12.2)
    cv = c.max() with (item);
    uv = u.min() with (item);
    cv = cq.min();
    sd.sort() with (item);
    hv = ha.max();
    hv = ha.min();
    ev.rsort();
    evv = ev.min();
    evv = ev.max();
    sv = sq.min();
    sv = sq.max() with (item);
    uv = u.max();
    // Good: keys of a scalar of each element
    cv = c.max() with (item.rank);
    uv = u.min() with (item[0]);
  end
endmodule
