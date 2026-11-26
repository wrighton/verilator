// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// No hierarchical name may reference an automatic variable of a task or function, also
// within its own block (IEEE 1800-2023 13.3.1, 13.4.2)

module t;
  int r;

  task automatic tka;
    begin : c
      int y;
      y = 7;
      begin : d
        r = c.y;  // BAD
      end
    end
  endtask

  function automatic int fn(int v);
    begin : e
      int z;
      z = v * 2;
      return e.z;  // BAD
    end
  endfunction

  initial begin
    tka();
    r = fn(21);
  end
endmodule
