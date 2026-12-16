// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2022 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 18.16: when all randcase items have zero weights no branch is
// taken, a warning may be issued, and execution continues

module t;

  initial begin
    begin
      // Test: constant zero weight
      randcase
        0: `stop;
      endcase
    end

    begin
      // Test: several items, all weights zero at run time
      int c;
      int unsigned wa;
      int unsigned wb;
      c = 0;
      wa = 32'($time);
      wb = 32'($time) * 3;
      randcase
        wa: c += 1;
        wb: c += 2;
      endcase
      `checkd(c, 0);
    end

    begin
      // Test: weights zero on some executions only
      int taken;
      int unsigned wz;
      int unsigned w;
      taken = 0;
      wz = 32'($time);
      for (int i = 0; i < 4; ++i) begin
        w = i % 2;
        randcase
          w: taken++;
          wz: `stop;
        endcase
        `checkd(taken, (i + 1) / 2);
      end
    end

    begin
      // Test: randsequence alternatives that all have weight zero
      int c;
      int unsigned w;
      c = 0;
      w = 32'($time);
      randsequence(main)
        main : one := w | two := w;
        one : { c += 1; };
        two : { c += 2; };
      endsequence
      `checkd(c, 0);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
