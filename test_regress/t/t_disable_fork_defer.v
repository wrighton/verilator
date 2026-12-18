// DESCRIPTION: Verilator: Verilog Test module
//
// A deferred assertion report pending in a named block that is the statement of a fork branch,
// so the outermost scope of its process, flushed when the block disables itself (IEEE 1800-2023
// 16.4.4), and not flushed for a block nested in one
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  int outer = 0;
  int nested = 0;
  bit f = 0;
  function void record_outer();
    outer++;
  endfunction
  function void record_nested();
    nested++;
  endfunction
  initial begin
    fork
      begin : fb
        assert #0 (f)
        else record_outer();
        disable fb;
      end
      begin : fo
        begin : fi
          assert #0 (f)
          else record_nested();
          disable fi;
        end
      end
    join
    #1;
    `checkd(outer, 0);
    `checkd(nested, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
