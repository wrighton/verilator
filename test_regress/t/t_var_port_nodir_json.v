// DESCRIPTION: Verilator: Ports without a direction, in the JSON output
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2021 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilator lint_off MULTITOP

module mh0 (wire x_inout_wire_logic);
endmodule
module mh3 ([5:0] x_inout_wire_logic_p6);
endmodule
module mh14(wire x_inout_wire_logic, y_inout_wire_logic_p8 [7:0]);
endmodule
module mh16([5:0] x_inout_wire_logic_p6, wire y_inout_wire_logic);
endmodule

// Net type or implicit data type with no direction, after the IEEE examples
typedef logic [2:0] mn_t;
module mn0 (wire logic [6:0] x_inout_wire_logic_p7);
endmodule
module mn1 (wire integer x_inout_wire_integer, wire mn_t y_inout_wire_mn_t);
endmodule
module mn2 (signed x_inout_wire_logic_signed, signed [4:0] y_inout_wire_logic_signed_p5);
endmodule
module mn3 (wire signed x_inout_wire_logic_signed);
endmodule
module mn4 (input [2:0] x_input_wire_logic_p3, wire y_input_wire_logic,
            signed z_input_wire_logic_signed, [1:0] w_input_wire_logic_p2);
endmodule
module mn5 (output [2:0] x_output_wire_logic_p3, wire y_output_wire_logic,
            signed [1:0] z_output_wire_logic_signed_p2);
endmodule
