// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define STRINGIFY(x) `"x`"
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The drivers of an input port whose omitted kind defaults to a net (IEEE 1800-2023 23.2.2.3) keep
// their strengths as for a port declared as a wire, where the port is driven inside its module and
// so coerced to inout, which IEEE 1800-2023 23.3.3.1 makes optional. Cases as in
// t_strength_port_kindless.

// Driving its input port, a cell reports ASSIGNIN; the port is coerced to inout (IEEE 1800-2023
// 23.3.3.1)
// verilator lint_off ASSIGNIN

module pad_ib_k (
    input x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_ib_w (
    input wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_ia_k (
    input x,
    input wire d,
    input wire en,
    output wire seen
);
  assign (weak0, weak1) x = d;
  assign seen = x;
endmodule

module pad_ia_w (
    input wire x,
    input wire d,
    input wire en,
    output wire seen
);
  assign (weak0, weak1) x = d;
  assign seen = x;
endmodule

module pad_il_k (
    input logic x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_il_w (
    input wire logic x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_pd_k (
    input x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_pd_w (
    input wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_wo_k (
    input x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

module pad_wo_w (
    input wire x,
    input wire d,
    input wire en,
    output wire seen
);
  buf (weak0, weak1) g (x, d);
  assign seen = x;
endmodule

// verilator lint_off ASSIGNIN
// The pad cell of a probe detection pad, driven weakly low, through a pass-through port
module probe (
    input pad,
    output seen
);
  buf (weak0, weak1) p0 (pad, 1'b0);
  assign seen = pad;
endmodule
// verilator lint_on ASSIGNIN
module tech (
    input logic en,
    output logic wm
);
  probe c0 (
      .pad(en),
      .seen(wm)
  );
endmodule

// verilator lint_on ASSIGNIN

module t;
  logic a = 1'b0;
  logic d = 1'b1;
  logic en = 1'b0;

  // Test: A weak gate, against a strong driver of the net
  wire p_ib_k;
  wire s_ib_k;
  assign p_ib_k = a;
  pad_ib_k u_ib_k (
      p_ib_k,
      d,
      en,
      s_ib_k
  );
  wire p_ib_w;
  wire s_ib_w;
  assign p_ib_w = a;
  pad_ib_w u_ib_w (
      p_ib_w,
      d,
      en,
      s_ib_w
  );

  // Test: A weak continuous assignment, against a strong driver
  wire p_ia_k;
  wire s_ia_k;
  assign p_ia_k = a;
  pad_ia_k u_ia_k (
      p_ia_k,
      d,
      en,
      s_ia_k
  );
  wire p_ia_w;
  wire s_ia_w;
  assign p_ia_w = a;
  pad_ia_w u_ia_w (
      p_ia_w,
      d,
      en,
      s_ia_w
  );

  // Test: Of a data type, against a strong driver
  wire p_il_k;
  wire s_il_k;
  assign p_il_k = a;
  pad_il_k u_il_k (
      p_il_k,
      d,
      en,
      s_il_k
  );
  wire p_il_w;
  wire s_il_w;
  assign p_il_w = a;
  pad_il_w u_il_w (
      p_il_w,
      d,
      en,
      s_il_w
  );

  // Test: Against a pull of the net, which is stronger
  wire p_pd_k;
  wire s_pd_k;
  pulldown (p_pd_k);
  pad_pd_k u_pd_k (
      p_pd_k,
      d,
      en,
      s_pd_k
  );
  wire p_pd_w;
  wire s_pd_w;
  pulldown (p_pd_w);
  pad_pd_w u_pd_w (
      p_pd_w,
      d,
      en,
      s_pd_w
  );

  // Test: Against a strong driver of a wired-or net
  wor p_wo_k;
  wire s_wo_k;
  assign p_wo_k = a;
  pad_wo_k u_wo_k (
      p_wo_k,
      d,
      en,
      s_wo_k
  );
  wor p_wo_w;
  wire s_wo_w;
  assign p_wo_w = a;
  pad_wo_w u_wo_w (
      p_wo_w,
      d,
      en,
      s_wo_w
  );

  // Test: the probe pad follows a strong driver through the pass-through port, and is low
  // undriven
  logic pen = 1'b1;
  wire pe, pwm, pz, pzwm;
  assign pe = pen;
  tech u_pe (
      .en(pe),
      .wm(pwm)
  );
  tech u_pz (
      .en(pz),
      .wm(pzwm)
  );
  initial begin
    #1;
    `checkh({pe, pwm, pz, pzwm}, 4'b1100);
    pen = 1'b0;
    #1;
    `checkh({pe, pwm, pz, pzwm}, 4'b0000);
  end

  initial begin
    #1;
    `checkh({p_ib_k, s_ib_k}, {p_ib_w, s_ib_w});
    `checkh({p_ib_k, s_ib_k}, 2'b00);
    `checkh({p_ia_k, s_ia_k}, {p_ia_w, s_ia_w});
    `checkh({p_ia_k, s_ia_k}, 2'b00);
    `checkh({p_il_k, s_il_k}, {p_il_w, s_il_w});
    `checkh({p_il_k, s_il_k}, 2'b00);
    `checkh({p_pd_k, s_pd_k}, {p_pd_w, s_pd_w});
    `checkh({p_pd_k, s_pd_k}, 2'b00);
    `checkh({p_wo_k, s_wo_k}, {p_wo_w, s_wo_w});
    `checkh({p_wo_k, s_wo_k}, 2'b00);
    a = 1'b1;
    d = 1'b0;
    en = 1'b1;
    #1;
    `checkh({p_ib_k, s_ib_k}, {p_ib_w, s_ib_w});
    `checkh({p_ib_k, s_ib_k}, 2'b11);
    `checkh({p_ia_k, s_ia_k}, {p_ia_w, s_ia_w});
    `checkh({p_ia_k, s_ia_k}, 2'b11);
    `checkh({p_il_k, s_il_k}, {p_il_w, s_il_w});
    `checkh({p_il_k, s_il_k}, 2'b11);
    `checkh({p_pd_k, s_pd_k}, {p_pd_w, s_pd_w});
    `checkh({p_pd_k, s_pd_k}, 2'b00);
    `checkh({p_wo_k, s_wo_k}, {p_wo_w, s_wo_w});
    `checkh({p_wo_k, s_wo_k}, 2'b11);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
