// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

// item.index of an array of any low bound is extended and warned of as an int. The order of
// find_index results is unspecified (IEEE 1800-2023 7.12.1), so they are sorted
module t;
  int z[4];
  int m[-2:1];
  int md[1:-2];
  int qi[$];
  int qv[$];
  initial begin
    qi = z.find_index with (item.index == 64'd2);
    `checkp(qi, "'{'h2}");
    m = '{5, 7, 6, 8};
    md = '{8, 6, 7, 5};
    qi = m.find_index with (item.index + 64'd0 == 64'd0);
    `checkp(qi, "'{'h0}");
    qi = m.find_index with (item.index + 64'd0 == 64'd1);
    `checkp(qi, "'{'h1}");
    qv = m.min with (item.index + 64'h0);
    `checkh(qv[0], 6);
    qi = m.find_index with (item.index + 33'd0 == 33'd1);
    `checkp(qi, "'{'h1}");
    qi = m.find_index with (item.index + 33'd0 == 33'h0_ffff_ffff);
    `checkp(qi, "'{'hffffffff}");
    qi = md.find_index with (item.index + 64'd0 == 64'd1);
    `checkp(qi, "'{'h1}");
    qv = md.min with (item.index + 64'h0);
    `checkh(qv[0], 6);
    // item.index as a logical operand
    qi = z.find_index with (!item.index);
    `checkp(qi, "'{'h0}");
    qi = m.find_index with (!item.index);
    `checkp(qi, "'{'h0}");
    qi = m.find_index with (item.index && item > 6);
    qi.sort;
    `checkp(qi, "'{'hffffffff, 'h1}");
    qi = m.find_index with (item.index || item == 6);
    `checkh(qi.size(), 4);
    qi = m.find_index with ((item.index == 1) -> (item == 6));
    qi.sort;
    `checkp(qi, "'{'hfffffffe, 'hffffffff, 'h0}");
    qi = m.find_index with ((item.index == 1) <-> (item == 6));
    qi.sort;
    `checkp(qi, "'{'hfffffffe, 'hffffffff}");
    qi = m.find_index with (item.index ? item == 8 : 1'b1);
    qi.sort;
    `checkp(qi, "'{'h0, 'h1}");
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
