import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import 'package:simplpos_cashier/core/values.dart';

import 'payloads.dart';

part 'pos_rest_client.g.dart';

@RestApi()
abstract class PosRestClient {
  factory PosRestClient(Dio dio, {String? baseUrl}) = _PosRestClient;

  @POST('auth/login/')
  Future<LoginResponse> login(@Body() LoginRequest request);

  @POST('auth/refresh/')
  Future<RefreshResponse> refresh(@Body() RefreshRequest request);

  @POST('sales/quote/')
  @DioResponseType(ResponseType.plain)
  Future<String?> quote(
    @Header('Authorization') String? token,
    @Body() Json sale,
  );

  @POST('sales/')
  @DioResponseType(ResponseType.plain)
  Future<String?> sell(
    @Header('Authorization') String? token,
    @Body() Json sale,
  );

  @POST('shifts/open/')
  @DioResponseType(ResponseType.plain)
  Future<String?> openShift(
    @Header('Authorization') String? token,
    @Body() OpenShiftRequest request,
  );

  @POST('shifts/{id}/change_cashier/')
  @DioResponseType(ResponseType.plain)
  Future<String?> takeShift(
    @Header('Authorization') String? token,
    @Path('id') int id,
    @Body() ShiftHandoverRequest request,
  );

  @POST('shifts/{id}/close/')
  @DioResponseType(ResponseType.plain)
  Future<String?> closeShift(
    @Header('Authorization') String? token,
    @Path('id') int id,
    @Body() CloseShiftRequest request,
  );

  @POST('customers/')
  @DioResponseType(ResponseType.plain)
  Future<String?> createCustomer(
    @Header('Authorization') String? token,
    @Body() CreateCustomerRequest request,
  );

  @POST('inventories/{id}/items/')
  @DioResponseType(ResponseType.plain)
  Future<String?> countInventory(
    @Header('Authorization') String? token,
    @Path('id') int id,
    @Body() List<InventoryCountRequest> counts,
  );

  // The admin uses a common list and document editor. Their existing endpoints
  // may return a raw list, a paginated object, a detail object or null.
  @GET('{route}')
  @DioResponseType(ResponseType.plain)
  Future<dynamic> get(
    @Header('Authorization') String? token,
    @Path('route') String route,
    @Queries() Map<String, String> query,
  );

  @POST('{route}')
  @DioResponseType(ResponseType.plain)
  Future<dynamic> post(
    @Header('Authorization') String? token,
    @Path('route') String route,
    @Body() dynamic body,
  );

  @PATCH('{route}')
  @DioResponseType(ResponseType.plain)
  Future<dynamic> patch(
    @Header('Authorization') String? token,
    @Path('route') String route,
    @Body() dynamic body,
  );

  @DELETE('{route}')
  @DioResponseType(ResponseType.plain)
  Future<dynamic> delete(
    @Header('Authorization') String? token,
    @Path('route') String route,
  );
}
