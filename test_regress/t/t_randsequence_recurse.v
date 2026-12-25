// DESCRIPTION: Verilator: Verilog Test module
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;

  initial begin

    int o;
    int i;
    o = 0;
    i = 0;

    randsequence(main)
      main : add /*1*/ add /*1*/ recurse /* 2 */ recurse /* 0 */;
      recurse: { i++; if (i >= 3) break; } add recurse;
      add: { o++; } ;
      unused: { o = 0; } unused_sub;
      unused_sub: unused;
    endsequence

    `checkd(o, 4);

    // recursion with many paths
    o = 0;
    randsequence(p0)
      p0 : p1 p1;
      p1 : p2 p2;
      p2 : p3 p3;
      p3 : p4 p4;
      p4 : p5 p5;
      p5 : p6 p6;
      p6 : p7 p7;
      p7 : p8 p8;
      p8 : p9 p9;
      p9 : p10 p10;
      p10 : p11 p11;
      p11 : p12 p12;
      p12 : p13 p13;
      p13 : p14 p14;
      p14 : { ++o; } more;
      more : if (o == 1) p0;
    endsequence
    `checkd(o, 2 ** 15);

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
