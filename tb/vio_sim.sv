`timescale 1ns/1ps
// Simulation-only level controls. Never included in the synthesis file set.
module lift_vio(input wire clk,
    output logic [6:0] probe_out0=0,probe_out1=0,
    output logic probe_out2=0,
    input wire [1:0] probe_in0,
    input wire [5:0] probe_in1,
    input wire [3:0] probe_in2,
    input wire [5:0] probe_in3,
    input wire [15:0] probe_in4,probe_in5,probe_in6,probe_in7
);
endmodule
