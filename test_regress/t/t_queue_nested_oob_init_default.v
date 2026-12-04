// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A queue that is an element of a queue, dynamic or associative array reads past its end as the
// value of its element type, for an unpacked struct with the initial assignments of its members
// (IEEE 1800-2023 7.4.6), also when it was assigned with its container from a literal, pushed or
// inserted from one, or copied from another container
module t;
  typedef struct {
    int v = 5;
    int w = 7;
  } s_t;
  typedef s_t q_t[$];

  // Pushes into its queue of queues while an element of it is passed by reference
  class Holder;
    s_t qq[$][$];
    function void push_pinned(ref q_t e);
      qq.push_back('{'{v: 31, w: 32}});
      qq.insert(0, '{'{v: 33, w: 34}});
      e.push_back('{v: 35, w: 36});
    endfunction
  endclass

  s_t qq[$][$];
  s_t dq[][$];
  s_t aq[int][$];
  s_t src[$][$];
  s_t plain[$];

  initial begin
    automatic Holder h = new;
    // Control: a queue of the element type
    plain = '{'{v: 1, w: 2}};
    `checkd(plain[4].v, 5);
    `checkd(plain[4].w, 7);
    // Assigned with its container from a literal
    qq = '{'{'{v: 1, w: 2}}};
    `checkd(qq[0][0].v, 1);
    `checkd(qq[0][5].v, 5);
    `checkd(qq[0][5].w, 7);
    // Pushed or inserted from a literal
    qq.push_back('{'{v: 3, w: 4}});
    `checkd(qq[1][3].v, 5);
    qq.push_front('{'{v: 9, w: 10}});
    `checkd(qq[0][2].w, 7);
    qq.insert(1, '{'{v: 11, w: 12}});
    `checkd(qq[1][1].v, 5);
    `checkd(qq.size(), 4);
    // Copied from another container whose elements came from a literal
    src = '{'{'{v: 8, w: 9}}};
    qq = src;
    `checkd(qq[0][0].v, 8);
    `checkd(qq[0][2].v, 5);
    `checkd(src[0][2].w, 7);
    // An element of a dynamic array
    dq = new[2];
    dq[0] = '{'{v: 1, w: 2}};
    `checkd(dq[0][4].v, 5);
    `checkd(dq[1][0].w, 7);
    dq = '{'{'{v: 13, w: 14}}, '{}};
    `checkd(dq[0][1].v, 5);
    `checkd(dq[1][0].w, 7);
    // An entry of an associative array
    aq[3] = '{'{v: 1, w: 2}};
    `checkd(aq[3][9].w, 7);
    aq = '{3: '{'{v: 15, w: 16}}};
    `checkd(aq[3][1].v, 5);
    `checkd(aq[4][0].w, 7);
    // While an element is passed by reference
    h.qq = '{'{'{v: 1, w: 2}}};
    h.push_pinned(h.qq[0]);
    `checkd(h.qq.size(), 3);
    `checkd(h.qq[0][0].v, 33);
    `checkd(h.qq[0][1].v, 5);
    `checkd(h.qq[1][1].v, 35);
    `checkd(h.qq[1][2].w, 7);
    `checkd(h.qq[2][1].v, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
