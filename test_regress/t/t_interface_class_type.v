// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Interface-based typedefs of a class declared in the interface (IEEE 1800-2023 6.18)

// Uses the interface before it is declared
module early (
    bus b,
    output int o
);
  typedef b.item item_t;
  item_t it;
  initial begin
    it = new;
    o = it.bits();
  end
endmodule

interface bus #(
    parameter int W = 4
);
  class item;
    typedef logic [W+1:0] wide_t;
    logic [W-1:0] data;
    function int bits();
      return $bits(data);
    endfunction
  endclass
  class scaled #(
      int P = 3
  );
    function int get(int v);
      return v * P;
    endfunction
  endclass
  item held;
  logic sig;
  modport mp(input sig);
endinterface

interface outer;
  bus #(.W(9)) inner ();
endinterface

module user (
    bus b,
    output int o[4]
);
  typedef b.item item_t;
  typedef item_t::wide_t wide_t;
  typedef b.scaled scaled_t;
  class derived extends item_t;
    function int twice();
      return super.bits() * 2;
    endfunction
  endclass
  item_t it;
  scaled_t sc;
  derived de;
  initial begin
    it = new;
    sc = new;
    de = new;
    it.data = '1;
    b.held = it;
    o[0] = int'(b.held.data);
    o[1] = $bits(wide_t);
    o[2] = sc.get(5);
    o[3] = de.twice();
  end
endmodule

module user_modport (
    bus.mp b,
    output int o
);
  typedef b.item item_t;
  item_t it;
  initial begin
    it = new;
    o = it.bits();
  end
endmodule

module user_array (
    bus b[2],
    output int o
);
  typedef b[1].item item_t;
  item_t it;
  initial begin
    it = new;
    o = it.bits();
  end
endmodule

module user_nested (
    outer b,
    output int o
);
  typedef b.inner.item item_t;
  item_t it;
  initial begin
    it = new;
    o = it.bits();
  end
endmodule

module t;
  bus #(.W(6)) six ();
  bus #(.W(7)) seven ();
  bus #(.W(8)) eights[2] ();
  outer nested ();

  int early_o;
  early u_early (
      .b(seven),
      .o(early_o)
  );
  int six_o[4];
  user u_six (
      .b(six),
      .o(six_o)
  );
  int seven_o[4];
  user u_seven (
      .b(seven),
      .o(seven_o)
  );
  int modport_o;
  user_modport u_modport (
      .b(six),
      .o(modport_o)
  );
  int array_o;
  user_array u_array (
      .b(eights),
      .o(array_o)
  );
  int nested_o;
  user_nested u_nested (
      .b(nested),
      .o(nested_o)
  );

  initial begin
    #1;
    `checkd(early_o, 7);
    `checkd(six_o[0], 63);
    `checkd(six_o[1], 8);
    `checkd(six_o[2], 15);
    `checkd(six_o[3], 12);
    `checkd(seven_o[0], 127);
    `checkd(seven_o[1], 9);
    `checkd(seven_o[2], 15);
    `checkd(seven_o[3], 14);
    `checkd(modport_o, 6);
    `checkd(array_o, 8);
    `checkd(nested_o, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
