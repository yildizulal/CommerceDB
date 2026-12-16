USE [CommerceDB]
GO

SET ANSI_NULLS ON
GO

SET QUOTED_IDENTIFIER ON
GO

IF OBJECT_ID(N'dbo.Orders', N'U') IS NULL
BEGIN
CREATE TABLE [dbo].[Orders](
	[OrderId] [bigint] IDENTITY(1,1) NOT NULL,
	[OrderNumber] [nvarchar](50) NOT NULL,
	[CustomerId] [int] NOT NULL,
	[OrderStatus] [varchar](20) NOT NULL,
	[CurrencyCode] [char](3) NOT NULL,
	[Subtotal] [decimal](19, 2) NOT NULL,
	[DiscountAmount] [decimal](19, 2) NOT NULL,
	[TaxAmount] [decimal](19, 2) NOT NULL,
	[ShippingAmount] [decimal](19, 2) NOT NULL,
	[TotalAmount]  AS (CONVERT([decimal](19,2),(([Subtotal]-[DiscountAmount])+[TaxAmount])+[ShippingAmount])) PERSISTED,
	[CustomerNotes] [nvarchar](1000) NULL,
	[InternalNotes] [nvarchar](1000) NULL,
	[CreatedByUserId] [int] NULL,
	[OrderDate] [datetime2](0) NOT NULL,
	[ConfirmedAt] [datetime2](0) NULL,
	[ProcessingAt] [datetime2](0) NULL,
	[ShippedAt] [datetime2](0) NULL,
	[DeliveredAt] [datetime2](0) NULL,
	[CompletedAt] [datetime2](0) NULL,
	[CancelledAt] [datetime2](0) NULL,
	[ReturnedAt] [datetime2](0) NULL,
	[CancellationReason] [nvarchar](500) NULL,
	[CreatedAt] [datetime2](0) NOT NULL,
	[UpdatedAt] [datetime2](0) NULL,

 CONSTRAINT [PK_Orders] PRIMARY KEY CLUSTERED 
(
	[OrderId] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY],
 CONSTRAINT [UQ_Orders_OrderNumber] UNIQUE NONCLUSTERED 
(
	[OrderNumber] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON, OPTIMIZE_FOR_SEQUENTIAL_KEY = OFF) ON [PRIMARY]
) ON [PRIMARY]

ALTER TABLE [dbo].[Orders] ADD  CONSTRAINT [DF_Orders_OrderStatus]  DEFAULT ('PENDING') FOR [OrderStatus]

ALTER TABLE [dbo].[Orders] ADD  CONSTRAINT [DF_Orders_CurrencyCode]  DEFAULT ('TRY') FOR [CurrencyCode]

ALTER TABLE [dbo].[Orders] ADD  CONSTRAINT [DF_Orders_Subtotal]  DEFAULT ((0)) FOR [Subtotal]

ALTER TABLE [dbo].[Orders] ADD  CONSTRAINT [DF_Orders_DiscountAmount]  DEFAULT ((0)) FOR [DiscountAmount]

ALTER TABLE [dbo].[Orders] ADD  CONSTRAINT [DF_Orders_TaxAmount]  DEFAULT ((0)) FOR [TaxAmount]

ALTER TABLE [dbo].[Orders] ADD  CONSTRAINT [DF_Orders_ShippingAmount]  DEFAULT ((0)) FOR [ShippingAmount]

ALTER TABLE [dbo].[Orders] ADD  CONSTRAINT [DF_Orders_OrderDate]  DEFAULT (sysutcdatetime()) FOR [OrderDate]

ALTER TABLE [dbo].[Orders] ADD  CONSTRAINT [DF_Orders_CreatedAt]  DEFAULT (sysutcdatetime()) FOR [CreatedAt]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [FK_Orders_Customers] FOREIGN KEY([CustomerId])
REFERENCES [dbo].[Customers] ([CustomerId])

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [FK_Orders_Customers]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [FK_Orders_Users] FOREIGN KEY([CreatedByUserId])
REFERENCES [dbo].[Users] ([UserId])

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [FK_Orders_Users]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_Cancellation] CHECK  (([CancelledAt] IS NULL AND [CancellationReason] IS NULL OR [CancelledAt] IS NOT NULL AND [CancelledAt]>=[OrderDate] AND [ShippedAt] IS NULL AND ([ConfirmedAt] IS NULL OR [CancelledAt]>=[ConfirmedAt]) AND ([ProcessingAt] IS NULL OR [CancelledAt]>=[ProcessingAt]) AND [CancellationReason] IS NOT NULL AND len(Trim([CancellationReason]))>(0)))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_Cancellation]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_CompletedAt] CHECK  (([CompletedAt] IS NULL OR [DeliveredAt] IS NOT NULL AND [CompletedAt]>=[DeliveredAt]))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_CompletedAt]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_ConfirmedAt] CHECK  (([ConfirmedAt] IS NULL OR [ConfirmedAt]>=[OrderDate]))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_ConfirmedAt]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_CurrencyCode] CHECK  (([CurrencyCode]='EUR' OR [CurrencyCode]='USD' OR [CurrencyCode]='TRY'))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_CurrencyCode]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_DeliveredAt] CHECK  (([DeliveredAt] IS NULL OR [ShippedAt] IS NOT NULL AND [DeliveredAt]>=[ShippedAt]))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_DeliveredAt]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_DiscountAmount] CHECK  (([DiscountAmount]>=(0) AND [DiscountAmount]<=[Subtotal]))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_DiscountAmount]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_OrderNumber] CHECK  ((len(Trim([OrderNumber]))>(0)))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_OrderNumber]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_OrderStatus] CHECK  (([OrderStatus]='RETURNED' OR [OrderStatus]='CANCELLED' OR [OrderStatus]='COMPLETED' OR [OrderStatus]='DELIVERED' OR [OrderStatus]='SHIPPED' OR [OrderStatus]='PROCESSING' OR [OrderStatus]='CONFIRMED' OR [OrderStatus]='PENDING'))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_OrderStatus]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_ProcessingAt] CHECK  (([ProcessingAt] IS NULL OR [ConfirmedAt] IS NOT NULL AND [ProcessingAt]>=[ConfirmedAt]))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_ProcessingAt]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_ReturnedAt] CHECK  (([ReturnedAt] IS NULL OR [DeliveredAt] IS NOT NULL AND [ReturnedAt]>=[DeliveredAt] AND ([CompletedAt] IS NULL OR [ReturnedAt]>=[CompletedAt])))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_ReturnedAt]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_ShippedAt] CHECK  (([ShippedAt] IS NULL OR [ProcessingAt] IS NOT NULL AND [ShippedAt]>=[ProcessingAt]))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_ShippedAt]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_ShippingAmount] CHECK  (([ShippingAmount]>=(0)))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_ShippingAmount]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_StatusConsistency] CHECK  (([OrderStatus]='PENDING' AND [ConfirmedAt] IS NULL AND [ProcessingAt] IS NULL AND [ShippedAt] IS NULL AND [DeliveredAt] IS NULL AND [CompletedAt] IS NULL AND [CancelledAt] IS NULL AND [ReturnedAt] IS NULL OR [OrderStatus]='CONFIRMED' AND [ConfirmedAt] IS NOT NULL AND [ProcessingAt] IS NULL AND [ShippedAt] IS NULL AND [DeliveredAt] IS NULL AND [CompletedAt] IS NULL AND [CancelledAt] IS NULL AND [ReturnedAt] IS NULL OR [OrderStatus]='PROCESSING' AND [ProcessingAt] IS NOT NULL AND [ShippedAt] IS NULL AND [DeliveredAt] IS NULL AND [CompletedAt] IS NULL AND [CancelledAt] IS NULL AND [ReturnedAt] IS NULL OR [OrderStatus]='SHIPPED' AND [ShippedAt] IS NOT NULL AND [DeliveredAt] IS NULL AND [CompletedAt] IS NULL AND [CancelledAt] IS NULL AND [ReturnedAt] IS NULL OR [OrderStatus]='DELIVERED' AND [DeliveredAt] IS NOT NULL AND [CompletedAt] IS NULL AND [CancelledAt] IS NULL AND [ReturnedAt] IS NULL OR [OrderStatus]='COMPLETED' AND [CompletedAt] IS NOT NULL AND [CancelledAt] IS NULL AND [ReturnedAt] IS NULL OR [OrderStatus]='CANCELLED' AND [CancelledAt] IS NOT NULL AND [ShippedAt] IS NULL AND [DeliveredAt] IS NULL AND [CompletedAt] IS NULL AND [ReturnedAt] IS NULL OR [OrderStatus]='RETURNED' AND [DeliveredAt] IS NOT NULL AND [ReturnedAt] IS NOT NULL AND [CancelledAt] IS NULL))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_StatusConsistency]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_Subtotal] CHECK  (([Subtotal]>=(0)))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_Subtotal]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_TaxAmount] CHECK  (([TaxAmount]>=(0)))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_TaxAmount]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_TotalAmount] CHECK  (([TotalAmount]>=(0)))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_TotalAmount]

ALTER TABLE [dbo].[Orders]  WITH CHECK ADD  CONSTRAINT [CK_Orders_UpdatedAt] CHECK  (([UpdatedAt] IS NULL OR [UpdatedAt]>=[CreatedAt]))

ALTER TABLE [dbo].[Orders] CHECK CONSTRAINT [CK_Orders_UpdatedAt]
PRINT 'Orders table created successfully.';
END
ELSE
    PRINT 'Orders table already exists.';
GO
