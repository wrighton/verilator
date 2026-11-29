// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface pbus #(
    parameter int W = 4
);
  typedef logic [W-1:0] word_t;
  logic [W-1:0] d;
endinterface

module kl #(
    parameter int P = 9,
    parameter type T = logic [1:0]
) (
    pbus b
);
  function automatic int width_of_p();
    return P - 4;
  endfunction
  typedef logic [P-1:0] p_t;
  typedef b.word_t w_t;
  logic [P-1:0] x;
  p_t xt;
  w_t xw;
  logic [$bits(b.d)-1:0] xb;
  var type(x) xq;
  T xp;
  logic [width_of_p()-1:0] xf;
endmodule
module karr #(
    parameter int P = 9
) (
    pbus b[2]
);
  logic [P-1:0] x;
endmodule

module kport (
    pbus b[2]
);
  logic [$bits(b[0].d)-1:0] y;
endmodule

module mid;
  pbus #(.W(5)) mb ();
  kl #(.P(7), .T(logic [3:0])) k (.b(mb));
endmodule

// Through interfaces whose parameters read an interface port of this module
module mid_port (
    pbus pb
);
  pbus #(.W(pb.W)) arr[2] ();
  kl #(.P(7)) ke (.b(arr[1]));
  karr #(.P(8)) kw (.b(arr));
  if ($bits(ke.x) == 7) begin : g_elem
  end
  if ($bits(kw.x) == 8) begin : g_whole
  end
endmodule

module t;
  // Through an instance below another module
  mid m ();
  if ($bits(m.k.x) == 7) begin : g_below
  end
  // Of a type declared in the module, sized by what the instance overrides
  if ($bits(m.k.xt) == 7) begin : g_typedef
  end
  // Of a type declared in its interface, sized by what the interface overrides
  if ($bits(m.k.xw) == 5) begin : g_iface_typedef
  end
  // Sized through the interface, like an overridden parameter, its type, or a function of one
  if ($bits(m.k.xb) == 5) begin : g_iface_ref
  end
  if ($bits(m.k.xq) == 7) begin : g_type_of
  end
  if ($bits(m.k.xp) == 4) begin : g_type_param
  end
  if ($bits(m.k.xf) == 3) begin : g_function
  end
  pbus #(.W(6)) p6 ();
  mid_port mp (.pb(p6));
  // Connected through a generate block still to be built
  kl #(.P(6)) gl (.b(gb.bus));
  if ($bits(gl.x) == 6) begin : g_gen
  end
  if (1) begin : gb
    pbus bus ();
  end
  // Sized through an element of an interface array port, connected to an array declared later
  kport dl (.b(dlarr));
  if ($bits(dl.y) == 4) begin : g_port
  end
  pbus dlarr[2] ();
  // The same, connected to an array declared before, with its default parameters
  pbus d2[2] ();
  kport wd (.b(d2));
  if ($bits(wd.y) == 4) begin : g_port_arr
  end
endmodule
