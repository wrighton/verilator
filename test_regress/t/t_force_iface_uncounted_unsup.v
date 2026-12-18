// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of an interface's port, uses of a high impedance whose enable is not formed: of a
// value with a side effect, which would run again, and by $countbits of other than ones

interface pad_if (
    inout wire [5:0] p
);
endinterface

module t;
  wire [5:0] n;
  assign n = 6'h2a;
  pad_if i (.p(n));

  int calls = 0;
  function automatic int next_index();
    ++calls;
    return calls % 3;
  endfunction
  function automatic bit first_is_z();
    case (n[next_index()+:3])
      3'bzzz: return 1;
      default: return 0;
    endcase
  endfunction
  task check_count();
    if ($countbits(n, '0) != 1) $stop;
  endtask

  initial begin
    force i.p = 6'b1zzz0z;
    #1;
    if (n[next_index()+:3] !== 3'bzzz) $stop;
    if (!$isunknown(n[next_index()+:3])) $stop;
    if (!first_is_z()) $stop;
    case (n[next_index()+:3])
      3'bzzz: ;
      default: $stop;
    endcase
    if ($countbits(n, 'z) != 4) $stop;
    if ($countbits(n, '0, '1) != 2) $stop;
    check_count();
    // Supported, as a z bit is no one
    if ($countbits(n, '1) != 1) $stop;
    if ($countones(n) != 1) $stop;
    $finish;
  end
endmodule
