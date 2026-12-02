// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  logic [7:0] arr[3];
  logic [7:0] a = 8'h3;
  int calls = 0;

  // Calls with side effects in a pattern forced to an unpacked array
  function automatic logic [7:0] counted(logic [7:0] v);
    ++calls;
    return v + 8'h1;
  endfunction
  function automatic logic [7:0] shown(logic [7:0] v);
    $display("shown");
    return v + 8'h1;
  endfunction

  // Calls drawing random values, directly and in a function called
  function automatic logic [7:0] drawn(logic [7:0] v);
    return v + 8'($urandom % 200);
  endfunction
  function automatic logic [7:0] drawn_in(logic [7:0] v);
    return drawn(v) + 8'h1;
  endfunction

  // Calls of mutually recursive functions, one drawing a random value
  function automatic logic [7:0] rec_a(logic [7:0] v, int d);
    if (d > 0) return rec_b(v, d - 1);
    return v + 8'($urandom % 2);
  endfunction
  function automatic logic [7:0] rec_b(logic [7:0] v, int d);
    return rec_a(v, d);
  endfunction

  initial begin
    force arr = '{counted(a), 8'h2, 8'h3};
    force arr = '{8'h1, shown(a), 8'h3};
    force arr = '{8'h1, 8'h2, drawn(a)};
    force arr = '{drawn_in(a), 8'h2, 8'h3};
    force arr = '{rec_a(a, 2), 8'h2, 8'h3};
    force arr = '{8'h1, rec_b(a, 2), 8'h3};
  end
endmodule
