// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

module t;
  initial begin
    int q[$];
    int d[];
    int indices[$];
    int found[$];
    q = '{3, 1, 3, 2};
    d = '{5, 5, 6};
    indices = q.unique_index ();
    found = d.find_index with (item == 5);
`ifdef TEST_UNUSED
    // Results unused, so their index queue type becomes dead
`else
    `checkp(indices, "'{'h0, 'h1, 'h3}");
    `checkp(found, "'{'h0, 'h1}");
`endif
    `checkp(q, "'{'h3, 'h1, 'h3, 'h2}");
    `checkp(d, "'{'h5, 'h5, 'h6}");
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
