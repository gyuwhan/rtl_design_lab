`default_nettype none
`timescale 1ns/1ps

module toggle_sync(
    input wire      clk_src,
    input wire      rst_src_n,
    input wire      pulse_src,

    input wire      clk_dst,
    input wire      rst_dst_n,

    output wire     pulse_dst

);

reg tog_src, tog_dly;
wire tog_sync;
wire rst_src_n_sync, rst_dst_n_sync;

sync_2ff u_sync(
    .clk(clk_dst),
    .rst_n(rst_dst_n_sync),
    .d_async(tog_src),

    .q_sync(tog_sync)
);

reset_sync u_dst(
    .clk(clk_dst),
    .rst_async_n(rst_dst_n),
    .rst_sync_n(rst_dst_n_sync)
);

reset_sync u_src(
    .clk(clk_src),
    .rst_async_n(rst_src_n),
    .rst_sync_n(rst_src_n_sync)
);

always @(posedge clk_src or negedge rst_src_n_sync) begin
    if(!rst_src_n_sync) tog_src <= 1'b0;
    else if(pulse_src) tog_src <= ~tog_src;
end

always @(posedge clk_dst or negedge rst_dst_n_sync) begin
    if(!rst_dst_n_sync) tog_dly <= 1'b0;
    else tog_dly <= tog_sync;
end

assign pulse_dst = tog_dly ^ tog_sync;

endmodule

`default_nettype wire
