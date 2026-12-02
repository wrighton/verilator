// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An until reached through a nested implication, as of nexttime [N], or after a multi-cycle
// antecedent, and a top-level until of a sampled value function, pass and fail once for each
// attempt (IEEE 1800-2023 16.12.7, 16.12.10, 16.12.12), counted with a pass action and
// without one. The counts are those of a per-attempt reference; a nested implication is
// vacuous as its flattened antecedent is, so the pass counts include the vacuous passes.

module t (
    input clk
);
  localparam int END = 140;
  localparam int N = 24;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  int passes[N];
  int fails[N];
  int foFails[N];
  // nexttime [2] until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [2] ((b) until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[0];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[0];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [2] ((b) until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[0];
  end
  // nexttime [0] until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [0] ((b) until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[1];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[1];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [0] ((b) until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[1];
  end
  // nexttime [1] until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] ((b) until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[2];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[2];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] ((b) until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[2];
  end
  // nested nexttime until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] (nexttime [2] ((b) until (!d)))))
  begin
    if ($sampled(cyc) <= END) ++passes[3];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[3];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] (nexttime [2] ((b) until (!d)))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[3];
  end
  // multi-cycle antecedent until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((c) ##2 (1'b1)) |-> ((b) until (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[4];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[4];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((c) ##2 (1'b1)) |-> ((b) until (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[4];
  end
  // sampled value until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) until ($stable(c)))
  begin
    if ($sampled(cyc) <= END) ++passes[5];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[5];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) until ($stable(c)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[5];
  end
  // nexttime [2] s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [2] ((b) s_until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[6];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[6];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [2] ((b) s_until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[6];
  end
  // nexttime [0] s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [0] ((b) s_until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[7];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[7];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [0] ((b) s_until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[7];
  end
  // nexttime [1] s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] ((b) s_until (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[8];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[8];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] ((b) s_until (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[8];
  end
  // nested nexttime s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] (nexttime [2] ((b) s_until (!d)))))
  begin
    if ($sampled(cyc) <= END) ++passes[9];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[9];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] (nexttime [2] ((b) s_until (!d)))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[9];
  end
  // multi-cycle antecedent s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((c) ##2 (1'b1)) |-> ((b) s_until (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[10];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[10];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((c) ##2 (1'b1)) |-> ((b) s_until (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[10];
  end
  // sampled value s_until
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) s_until ($stable(c)))
  begin
    if ($sampled(cyc) <= END) ++passes[11];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[11];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) s_until ($stable(c)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[11];
  end
  // nexttime [2] until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [2] ((b) until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[12];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[12];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [2] ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[12];
  end
  // nexttime [0] until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [0] ((b) until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[13];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[13];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [0] ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[13];
  end
  // nexttime [1] until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] ((b) until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[14];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[14];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] ((b) until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[14];
  end
  // nested nexttime until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] (nexttime [2] ((b) until_with (!d)))))
  begin
    if ($sampled(cyc) <= END) ++passes[15];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[15];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] (nexttime [2] ((b) until_with (!d)))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[15];
  end
  // multi-cycle antecedent until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((c) ##2 (1'b1)) |-> ((b) until_with (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[16];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[16];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((c) ##2 (1'b1)) |-> ((b) until_with (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[16];
  end
  // sampled value until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) until_with ($stable(c)))
  begin
    if ($sampled(cyc) <= END) ++passes[17];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[17];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) until_with ($stable(c)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[17];
  end
  // nexttime [2] s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [2] ((b) s_until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[18];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[18];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [2] ((b) s_until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[18];
  end
  // nexttime [0] s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [0] ((b) s_until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[19];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[19];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [0] ((b) s_until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[19];
  end
  // nexttime [1] s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] ((b) s_until_with (!d))))
  begin
    if ($sampled(cyc) <= END) ++passes[20];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[20];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] ((b) s_until_with (!d))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[20];
  end
  // nested nexttime s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] (nexttime [2] ((b) s_until_with (!d)))))
  begin
    if ($sampled(cyc) <= END) ++passes[21];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[21];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (c) |-> (nexttime [1] (nexttime [2] ((b) s_until_with (!d)))))
  else begin
    if ($sampled(cyc) <= END) ++foFails[21];
  end
  // multi-cycle antecedent s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((c) ##2 (1'b1)) |-> ((b) s_until_with (!d)))
  begin
    if ($sampled(cyc) <= END) ++passes[22];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[22];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) ((c) ##2 (1'b1)) |-> ((b) s_until_with (!d)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[22];
  end
  // sampled value s_until_with
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) s_until_with ($stable(c)))
  begin
    if ($sampled(cyc) <= END) ++passes[23];
  end
  else begin
    if ($sampled(cyc) <= END) ++fails[23];
  end
  assert property (@(posedge clk) disable iff (cyc < 3 || cyc > END) (!c) s_until_with ($stable(c)))
  else begin
    if ($sampled(cyc) <= END) ++foFails[23];
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 20) begin
      `checkd(passes[0], 89);
      `checkd(fails[0], 47);
      `checkd(foFails[0], 47);
      `checkd(passes[1], 91);
      `checkd(fails[1], 47);
      `checkd(foFails[1], 47);
      `checkd(passes[2], 89);
      `checkd(fails[2], 48);
      `checkd(foFails[2], 48);
      `checkd(passes[3], 89);
      `checkd(fails[3], 47);
      `checkd(foFails[3], 47);
      `checkd(passes[4], 89);
      `checkd(fails[4], 47);
      `checkd(foFails[4], 47);
      `checkd(passes[5], 90);
      `checkd(fails[5], 48);
      `checkd(foFails[5], 48);
      `checkd(passes[6], 89);
      `checkd(fails[6], 47);
      `checkd(foFails[6], 47);
      `checkd(passes[7], 91);
      `checkd(fails[7], 47);
      `checkd(foFails[7], 47);
      `checkd(passes[8], 89);
      `checkd(fails[8], 48);
      `checkd(foFails[8], 48);
      `checkd(passes[9], 89);
      `checkd(fails[9], 47);
      `checkd(foFails[9], 47);
      `checkd(passes[10], 89);
      `checkd(fails[10], 47);
      `checkd(foFails[10], 47);
      `checkd(passes[11], 90);
      `checkd(fails[11], 48);
      `checkd(foFails[11], 48);
      `checkd(passes[12], 83);
      `checkd(fails[12], 53);
      `checkd(foFails[12], 53);
      `checkd(passes[13], 85);
      `checkd(fails[13], 53);
      `checkd(foFails[13], 53);
      `checkd(passes[14], 83);
      `checkd(fails[14], 54);
      `checkd(foFails[14], 54);
      `checkd(passes[15], 84);
      `checkd(fails[15], 52);
      `checkd(foFails[15], 52);
      `checkd(passes[16], 83);
      `checkd(fails[16], 53);
      `checkd(foFails[16], 53);
      `checkd(passes[17], 20);
      `checkd(fails[17], 118);
      `checkd(foFails[17], 118);
      `checkd(passes[18], 83);
      `checkd(fails[18], 53);
      `checkd(foFails[18], 53);
      `checkd(passes[19], 85);
      `checkd(fails[19], 53);
      `checkd(foFails[19], 53);
      `checkd(passes[20], 83);
      `checkd(fails[20], 54);
      `checkd(foFails[20], 54);
      `checkd(passes[21], 84);
      `checkd(fails[21], 52);
      `checkd(foFails[21], 52);
      `checkd(passes[22], 83);
      `checkd(fails[22], 53);
      `checkd(foFails[22], 53);
      `checkd(passes[23], 20);
      `checkd(fails[23], 118);
      `checkd(foFails[23], 118);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
