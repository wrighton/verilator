// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The check of the solved size of an array names the array and its file in the generated code
// only as protected

class Secret_holder;
  rand bit [7:0] secret_queue[$];
  rand int secret_dyn[];
  rand bit [3:0] secret_len;
  constraint c_sizes {
    secret_queue.size() == 32'(secret_len);
    secret_dyn.size() inside {[1 : 3]};
    secret_len inside {[2 : 5]};
  }
endclass

// An array of a member object, named through its handle
class Secret_member;
  rand bit [7:0] secret_member_queue[$];
endclass

class Secret_outer;
  rand Secret_member secret_inner;
  rand bit [3:0] secret_member_len;
  constraint c_sizes {
    secret_inner.secret_member_queue.size() == 32'(secret_member_len);
    secret_member_len inside {[1 : 4]};
  }
  function new;
    secret_inner = new;
  endfunction
endclass

module t;
  initial begin
    automatic Secret_holder h = new;
    automatic Secret_outer o = new;
    int randomize_result;
    repeat (10) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1)
      `checkd(h.secret_queue.size(), 32'(h.secret_len))
      `checkd(h.secret_dyn.size() inside {[1 : 3]}, 1'b1)
    end
    repeat (10) begin
      randomize_result = o.randomize();
      `checkd(randomize_result, 1)
      `checkd(o.secret_inner.secret_member_queue.size(), 32'(o.secret_member_len))
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
