// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables written only in a 'with' clause of a built-in method are driven
// verilator lint_off DECLFILENAME
module t;
  // verilator lint_on DECLFILENAME
  int q[$];
  int k;
  int x;
  int seed;
  int fd;
  int v;
  int pv;
  int o;
  string line;
  int x2;
  int seed2;
  int pv2;

  function automatic int fo(input int a, output int b);
    b = a;
    return a;
  endfunction

  initial begin
    q = '{1, 2, 3};
    fd = $fopen("/dev/null", "r");
    k = q.sum with ($sscanf("7", "%d", x) + item);
    k += q.sum with (item ^ $random(seed));
    k += q.sum with ($fgets(line, fd));
    k += q.sum with ($fscanf(fd, "%d", v) + item);
    k += q.sum with ($value$plusargs("pv=%d", pv));
    k += q.sum with (fo(item, o));
    // Also directly in an argument of a built-in method
    q.push_back($sscanf("7", "%d", x2));
    q.push_back($random(seed2));
    q.push_back($value$plusargs("pv2=%d", pv2));
    if (k + x + seed + v + pv + o + x2 + seed2 + pv2 == 0 && line == "") $stop;
    $finish;
  end
endmodule
