// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The user's replacement of VL_PRINTF calls $display itself, before it prints its own text

module t;
  import "DPI-C" context function void notes(input bit on);
  export "DPI-C" function sv_note;

  int count = 0;

  function void sv_note();
    ++count;
    $display("[note %0d, of more characters than the text it comes before]", count);
  endfunction

  // The delays keep the texts apart, as those printed one after the other may be joined
  initial begin
    $display("no note");
    notes(1);
    $display("first");
    #1;
    $write("second, ");
    #1;
    $write("third\n");
    #1;
    $display("a fourth text, itself of more characters than any of the notes that come before %s",
             "each one");
    #1;
    $display("fifth %0d", 5);
    #1;
    notes(0);
    if (count != 5) $stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
